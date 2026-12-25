import AppKit
import CoreFoundation
import Darwin
import Foundation
import os

struct MediaPlaybackState: Equatable, Sendable {
    let pid: Int32
    let bundleIdentifier: String?
    let isPlaying: Bool
    let hasPlayableContent: Bool
}

private struct MediaRemoteNowPlayingInfo: Sendable {
    let playbackRate: Double?
    let hasPlayableContent: Bool

    init(_ info: NSDictionary?) {
        let prefix = "kMRMediaRemoteNowPlayingInfo"
        playbackRate = (info?["\(prefix)PlaybackRate"] as? NSNumber)?.doubleValue
        hasPlayableContent = ["UniqueIdentifier", "Title", "Duration"].contains { info?["\(prefix)\($0)"] != nil }
    }
}

/// Talks to the private MediaRemote framework: macOS has no public API to pause another app's playback.
@MainActor
private final class MediaRemoteBridge {
    typealias PlaybackStateCallback = @convention(block) @Sendable (Bool) -> Void
    typealias PIDCallback = @convention(block) @Sendable (Int32) -> Void
    typealias NowPlayingInfoCallback = @convention(block) @Sendable (CFDictionary?) -> Void
    typealias GetPlaybackState = @convention(c) (DispatchQueue, @escaping PlaybackStateCallback) -> Void
    typealias GetPID = @convention(c) (DispatchQueue, @escaping PIDCallback) -> Void
    typealias GetNowPlayingInfo = @convention(c) (DispatchQueue, @escaping NowPlayingInfoCallback) -> Void
    typealias SendCommand = @convention(c) (Int, CFDictionary?) -> Bool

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
            let commandSymbol = dlsym(handle, "MRMediaRemoteSendCommand")
        else {
            return nil
        }
        getPlaybackState = unsafeBitCast(stateSymbol, to: GetPlaybackState.self)
        getPID = unsafeBitCast(pidSymbol, to: GetPID.self)
        getNowPlayingInfo = unsafeBitCast(infoSymbol, to: GetNowPlayingInfo.self)
        sendCommand = unsafeBitCast(commandSymbol, to: SendCommand.self)
    }

    func state() async -> MediaPlaybackState? {
        async let playing = isPlaying()
        async let pid = nowPlayingPID()
        async let info = nowPlayingInfo()

        guard let resolvedPlaying = await playing,
            let resolvedPID = await pid,
            resolvedPID > 0,
            let resolvedInfo = await info
        else {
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
        let options =
            [
                "kMRMediaRemoteOptionDisableImplicitAppLaunchBehaviors": true
            ] as CFDictionary
        return sendCommand(command.rawValue, options)
    }

    private func isPlaying() async -> Bool? {
        await answer { reply in getPlaybackState(.main) { reply($0) } }
    }

    private func nowPlayingPID() async -> Int32? {
        await answer { reply in getPID(.main) { reply($0) } }
    }

    private func nowPlayingInfo() async -> MediaRemoteNowPlayingInfo? {
        await answer { reply in
            getNowPlayingInfo(.main) { reply(MediaRemoteNowPlayingInfo($0 as NSDictionary?)) }
        }
    }

    /// MediaRemote may never call back, so every question has a deadline.
    private func answer<Value: Sendable>(
        _ ask: (_ reply: @escaping @Sendable (Value?) -> Void) -> Void
    ) async -> Value? {
        await withCheckedContinuation { continuation in
            let firstReply = FirstReply(continuation)
            ask { firstReply.resume(returning: $0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { firstReply.resume(returning: nil) }
        }
    }
}

/// Resumes its continuation once, with whichever value comes first.
private final class FirstReply<Value: Sendable>: Sendable {
    private let continuation: OSAllocatedUnfairLock<CheckedContinuation<Value?, Never>?>

    init(_ continuation: CheckedContinuation<Value?, Never>) {
        self.continuation = OSAllocatedUnfairLock(initialState: continuation)
    }

    func resume(returning value: Value?) {
        let pending = continuation.withLock { continuation in
            defer { continuation = nil }
            return continuation
        }
        pending?.resume(returning: value)
    }
}

@MainActor
final class MediaPlaybackController {
    enum Command: Int, Equatable {
        case play = 0
        case pause = 1
    }

    /// Since macOS 15.4 MediaRemote answers only Apple's own processes; everyone else sees no player at all.
    static let isSupportedBySystem = if #available(macOS 15.4, *) { false } else { true }

    let isAvailable: Bool
    private let playbackState: () async -> MediaPlaybackState?
    private let commandSender: (Command) -> Bool
    private let processIsRunning: (Int32) -> Bool
    private var pausedSession: MediaPlaybackState?
    /// Changes with every request, so one waiting for a player's reply can tell it was overtaken.
    private var latestRequest = 0
    var pausedByVoiceInput: Bool { pausedSession != nil }

    convenience init() {
        let bridge = Self.isSupportedBySystem ? MediaRemoteBridge() : nil
        self.init(
            isAvailable: bridge != nil,
            playbackState: { await bridge?.state() },
            commandSender: { bridge?.send($0) ?? false },
            processIsRunning: { pid in
                guard let application = NSRunningApplication(processIdentifier: pid) else { return false }
                return !application.isTerminated
            }
        )
    }

    init(
        isAvailable: Bool = true,
        playbackState: @escaping () async -> MediaPlaybackState?,
        commandSender: @escaping (Command) -> Bool,
        processIsRunning: @escaping (Int32) -> Bool = { _ in true }
    ) {
        self.isAvailable = isAvailable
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
            processIsRunning(state.pid)
        else {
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
            current.hasPlayableContent
        else {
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
