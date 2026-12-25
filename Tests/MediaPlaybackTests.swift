import XCTest

@testable import AlphaVoiceInput

@MainActor
final class MediaPlaybackTests: XCTestCase {
    func testMediaResumesOnlyAfterVoiceInputPausedIt() async {
        var commands: [MediaPlaybackController.Command] = []
        var isPlaying = true
        let controller = MediaPlaybackController(
            playbackState: {
                MediaPlaybackState(
                    pid: 42,
                    bundleIdentifier: "com.example.Player",
                    isPlaying: isPlaying,
                    hasPlayableContent: true
                )
            },
            commandSender: {
                commands.append($0)
                isPlaying = $0 == .play
                return true
            }
        )

        let didPause = await controller.pauseIfPlaying()
        XCTAssertTrue(didPause)
        await controller.resumeIfNeeded()
        await controller.resumeIfNeeded()

        XCTAssertEqual(commands, [.pause, .play])
        XCTAssertFalse(controller.pausedByVoiceInput)
    }

    func testMediaAlreadyPausedIsNeverStarted() async {
        var commands: [MediaPlaybackController.Command] = []
        let controller = MediaPlaybackController(
            playbackState: {
                MediaPlaybackState(
                    pid: 42,
                    bundleIdentifier: "com.example.Player",
                    isPlaying: false,
                    hasPlayableContent: true
                )
            },
            commandSender: {
                commands.append($0)
                return true
            }
        )

        let didPause = await controller.pauseIfPlaying()
        XCTAssertFalse(didPause)
        await controller.resumeIfNeeded()

        XCTAssertTrue(commands.isEmpty)
    }

    func testStalePlayingFlagWithoutContentNeverSendsMediaCommands() async {
        var commands: [MediaPlaybackController.Command] = []
        let controller = MediaPlaybackController(
            playbackState: {
                MediaPlaybackState(
                    pid: 42,
                    bundleIdentifier: "com.apple.Music",
                    isPlaying: true,
                    hasPlayableContent: false
                )
            },
            commandSender: {
                commands.append($0)
                return true
            }
        )

        let didPause = await controller.pauseIfPlaying()
        XCTAssertFalse(didPause)
        await controller.resumeIfNeeded()
        XCTAssertTrue(commands.isEmpty)
    }

    func testChangedNowPlayingSessionIsNeverResumed() async {
        var commands: [MediaPlaybackController.Command] = []
        var state = MediaPlaybackState(
            pid: 42,
            bundleIdentifier: "com.spotify.client",
            isPlaying: true,
            hasPlayableContent: true
        )
        let controller = MediaPlaybackController(
            playbackState: { state },
            commandSender: {
                commands.append($0)
                if $0 == .pause {
                    state = MediaPlaybackState(
                        pid: 42,
                        bundleIdentifier: "com.spotify.client",
                        isPlaying: false,
                        hasPlayableContent: true
                    )
                }
                return true
            }
        )

        let didPause = await controller.pauseIfPlaying()
        XCTAssertTrue(didPause)
        state = MediaPlaybackState(
            pid: 77,
            bundleIdentifier: "com.apple.Music",
            isPlaying: false,
            hasPlayableContent: false
        )
        await controller.resumeIfNeeded()

        XCTAssertEqual(commands, [.pause])
        XCTAssertFalse(controller.pausedByVoiceInput)
    }

    func testNextRecordingKeepsMediaPausedWhenItOvertakesTheResume() async {
        let player = SlowPlayer()
        let controller = MediaPlaybackController(playbackState: player.state, commandSender: player.send)
        let first = Task { await controller.pauseIfPlaying() }
        await player.reply()
        _ = await first.value

        let resume = Task { await controller.resumeIfNeeded() }
        await player.waitForRequest()
        let stillPaused = await controller.pauseIfPlaying()
        await player.reply()
        await resume.value

        XCTAssertTrue(stillPaused)
        XCTAssertEqual(player.commands, [.pause])

        let lastResume = Task { await controller.resumeIfNeeded() }
        await player.reply()
        await lastResume.value
        XCTAssertEqual(player.commands, [.pause, .play])
    }

    func testCancelledStartNeverPausesMediaLater() async {
        let player = SlowPlayer()
        let controller = MediaPlaybackController(playbackState: player.state, commandSender: player.send)
        let pause = Task { await controller.pauseIfPlaying() }
        await player.waitForRequest()
        await controller.resumeIfNeeded()
        await player.reply()

        let didPause = await pause.value
        XCTAssertFalse(didPause)
        XCTAssertTrue(player.commands.isEmpty)
    }
}

/// Answers each state request only when the test says so.
@MainActor
private final class SlowPlayer {
    private(set) var commands: [MediaPlaybackController.Command] = []
    private var isPlaying = true
    private var pendingReply: CheckedContinuation<Void, Never>?

    func state() async -> MediaPlaybackState? {
        await withCheckedContinuation { pendingReply = $0 }
        return MediaPlaybackState(
            pid: 42, bundleIdentifier: "com.example.Player", isPlaying: isPlaying, hasPlayableContent: true
        )
    }

    func send(_ command: MediaPlaybackController.Command) -> Bool {
        commands.append(command)
        isPlaying = command == .play
        return true
    }

    func waitForRequest() async {
        while pendingReply == nil { await Task.yield() }
    }

    func reply() async {
        await waitForRequest()
        pendingReply?.resume()
        pendingReply = nil
    }
}
