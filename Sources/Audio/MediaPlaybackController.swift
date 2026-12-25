import AppKit
import CoreFoundation
import Darwin
import Foundation

struct MediaPlaybackState: Equatable, Sendable {
    let pid: Int32
    let bundleIdentifier: String?
    let isPlaying: Bool
    let hasPlayableContent: Bool
}

private struct MediaRemoteNowPlayingInfo: Sendable {
    let playbackRate: Double?
    let hasPlayableContent: Bool
}

private final class MediaRemoteBridge {
    typealias PlaybackStateCallback = @convention(block) (Bool) -> Void
    typealias PIDCallback = @convention(block) (Int32) -> Void
    typealias NowPlayingInfoCallback = @convention(block) (CFDictionary?) -> Void
    typealias GetPlaybackState = @convention(c) (DispatchQueue, PlaybackStateCallback) -> Void
    typealias GetPID = @convention(c) (DispatchQueue, PIDCallback) -> Void
    typealias GetNowPlayingInfo = @convention(c) (DispatchQueue, NowPlayingInfoCallback) -> Void
    typealias SendCommand = @convention(c) (Int, CFDictionary?) -> Bool

    private let handle: UnsafeMutableRawPointer
    private let getPlaybackState: GetPlaybackState
    private let getPID: GetPID
    private let getNowPlayingInfo: GetNowPlayingInfo
    private let sendCommand: SendCommand

    init?() {
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        guard let handle = dlopen(path, RTLD_NOW),
              let stateSymbol = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying"),
              let pidSymbol = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationPID"),
              let infoSymbol = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo"),
              let commandSymbol = dlsym(handle, "MRMediaRemoteSendCommand") else {
            return nil
        }
        self.handle = handle
        getPlaybackState = unsafeBitCast(stateSymbol, to: GetPlaybackState.self)
        getPID = unsafeBitCast(pidSymbol, to: GetPID.self)
        getNowPlayingInfo = unsafeBitCast(infoSymbol, to: GetNowPlayingInfo.self)
        sendCommand = unsafeBitCast(commandSymbol, to: SendCommand.self)
    }

    deinit { dlclose(handle) }

    func state() async -> MediaPlaybackState? {
        async let playing = isPlaying()
        async let pid = nowPlayingPID()
        async let info = nowPlayingInfo()

        guard let resolvedPlaying = await playing,
              let resolvedPID = await pid,
              resolvedPID > 0,
              let resolvedInfo = await info else {
            return nil
        }

        // MediaRemote can retain a stale `isPlaying` bit after its queue has
        // disappeared. Requiring both rate and item metadata rejects that state.
        let reallyPlaying = resolvedPlaying && (resolvedInfo.playbackRate ?? 0) > 0
        let application = NSRunningApplication(processIdentifier: resolvedPID)
        guard let application, !application.isTerminated else { return nil }

        return MediaPlaybackState(
            pid: resolvedPID,
            bundleIdentifier: application.bundleIdentifier,
            isPlaying: reallyPlaying,
            hasPlayableContent: resolvedInfo.hasPlayableContent
        )
    }

    func send(_ command: MediaPlaybackController.Command) -> Bool {
        // Never launch Music (or another default player) merely to handle Play.
        let options = [
            "kMRMediaRemoteOptionDisableImplicitAppLaunchBehaviors": true
        ] as CFDictionary
        return sendCommand(command.rawValue, options)
    }

    private func isPlaying() async -> Bool? {
        await withCheckedContinuation { continuation in
            let resolver = OptionalValueResolver<Bool>(continuation: continuation)
            let callback: PlaybackStateCallback = { resolver.resolve($0) }
            getPlaybackState(.main, callback)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                resolver.resolve(nil)
            }
        }
    }

    private func nowPlayingPID() async -> Int32? {
        await withCheckedContinuation { continuation in
            let resolver = OptionalValueResolver<Int32>(continuation: continuation)
            let callback: PIDCallback = { resolver.resolve($0) }
            getPID(.main, callback)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                resolver.resolve(nil)
            }
        }
    }

    private func nowPlayingInfo() async -> MediaRemoteNowPlayingInfo? {
        await withCheckedContinuation { continuation in
            let resolver = OptionalValueResolver<MediaRemoteNowPlayingInfo>(continuation: continuation)
            let callback: NowPlayingInfoCallback = { information in
                guard let dictionary = information as NSDictionary? else {
                    resolver.resolve(MediaRemoteNowPlayingInfo(
                        playbackRate: nil,
                        hasPlayableContent: false
                    ))
                    return
                }
                let playbackRate = (dictionary["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue
                let hasPlayableContent =
                    dictionary["kMRMediaRemoteNowPlayingInfoUniqueIdentifier"] != nil ||
                    dictionary["kMRMediaRemoteNowPlayingInfoTitle"] != nil ||
                    dictionary["kMRMediaRemoteNowPlayingInfoDuration"] != nil
                resolver.resolve(MediaRemoteNowPlayingInfo(
                    playbackRate: playbackRate,
                    hasPlayableContent: hasPlayableContent
                ))
            }
            getNowPlayingInfo(.main, callback)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                resolver.resolve(nil)
            }
        }
    }
}

private final class OptionalValueResolver<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value?, Never>?

    init(continuation: CheckedContinuation<Value?, Never>) {
        self.continuation = continuation
    }

    func resolve(_ value: Value?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}

@MainActor
final class MediaPlaybackController {
    enum Command: Int, Equatable {
        case play = 0
        case pause = 1
    }

    private let playbackState: () async -> MediaPlaybackState?
    private let commandSender: (Command) -> Bool
    private let processIsRunning: (Int32) -> Bool
    private var pausedSession: MediaPlaybackState?
    /// Changes with every request, so one waiting for a player's reply can tell it was overtaken.
    private var latestRequest = 0
    var pausedByVoiceInput: Bool { pausedSession != nil }

    convenience init() {
        let bridge = MediaRemoteBridge()
        self.init(
            playbackState: { await bridge?.state() },
            commandSender: { bridge?.send($0) ?? false },
            processIsRunning: { pid in
                guard let application = NSRunningApplication(processIdentifier: pid) else { return false }
                return !application.isTerminated
            }
        )
    }

    init(
        playbackState: @escaping () async -> MediaPlaybackState?,
        commandSender: @escaping (Command) -> Bool,
        processIsRunning: @escaping (Int32) -> Bool = { _ in true }
    ) {
        self.playbackState = playbackState
        self.commandSender = commandSender
        self.processIsRunning = processIsRunning
    }

    /// Returns whether media is paused for this recording.
    @discardableResult
    func pauseIfPlaying() async -> Bool {
        latestRequest += 1
        let request = latestRequest
        // Still paused by the previous recording, whose resume this request has just withdrawn.
        if pausedSession != nil { return true }
        guard let state = await playbackState(),
              request == latestRequest,
              state.isPlaying,
              state.hasPlayableContent,
              processIsRunning(state.pid) else {
            return false
        }
        guard commandSender(.pause) else {
            Log.media.warning("Unable to pause the current Now Playing session")
            return false
        }
        pausedSession = state
        Log.media.info("Paused media session pid=\(state.pid) for voice input")
        return true
    }

    func resumeIfNeeded() async {
        latestRequest += 1
        let request = latestRequest
        guard let session = pausedSession else { return }
        let current = await playbackState()
        guard request == latestRequest else { return }
        pausedSession = nil

        guard processIsRunning(session.pid) else {
            Log.media.info("Skipping media resume because the original player exited")
            return
        }
        guard let current,
              current.pid == session.pid,
              current.bundleIdentifier == session.bundleIdentifier,
              current.hasPlayableContent else {
            Log.media.info("Skipping media resume because the Now Playing session changed")
            return
        }
        guard !current.isPlaying else {
            Log.media.info("Skipping media resume because playback already resumed")
            return
        }
        guard commandSender(.play) else {
            Log.media.warning("Unable to resume the current Now Playing session")
            return
        }
        Log.media.info("Resumed media session pid=\(session.pid) after voice input")
    }
}
