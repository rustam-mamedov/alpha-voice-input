import AppKit
import XCTest

@testable import AlphaVoiceInput

/// Drives whole dictations: keyboard events go in, and the overlay phase, inserted text, history and analytics
/// come out. Only the microphone, the network and the target application are replaced.
@MainActor
final class AppCoordinatorTests: XCTestCase {
    private var app: TestApp!

    override func setUp() async throws { app = try TestApp() }

    override func tearDown() async throws {
        app.tearDown()
        app = nil
    }

    func testPushToTalkInsertsTheTranscriptionAndKeepsItInHistory() async throws {
        app.holdPushToTalk()
        try await app.wait(for: .listening)
        app.releasePushToTalk()
        try await app.wait(for: .success)
        try await app.waitForSession()

        XCTAssertEqual(app.inserter.texts, ["Fix the flaky test."])
        XCTAssertEqual(app.history.entries.map(\.text), ["Fix the flaky test."])
        XCTAssertFalse(FileManager.default.fileExists(atPath: app.recorder.files[0].path))
        let usage = try XCTUnwrap(app.analytics.sessions.first)
        XCTAssertEqual(usage.outcome, .success)
        XCTAssertEqual(usage.mode, .pushToTalk)
        XCTAssertEqual(usage.recordingDuration, 2)
        XCTAssertEqual(usage.wordCount, 4)
    }

    func testKeyReleasedDuringStartupEndsTheRecordingAsSoonAsItBegins() async throws {
        app.recorder.holdsStart = true
        app.holdPushToTalk()
        try await app.wait { app.recorder.isStarting }
        app.releasePushToTalk()
        await app.settle()
        app.recorder.finishStart()
        try await app.wait(for: .success)
        XCTAssertEqual(app.inserter.texts.count, 1)
    }

    func testCancelledStartNeverDisturbsTheNextRecording() async throws {
        app.recorder.holdsStart = true
        app.press(.handsFree)
        try await app.wait { app.recorder.isStarting }
        app.press(.escape)
        try await app.wait(for: .canceled)

        app.recorder.holdsStart = false
        app.press(.handsFree)
        try await app.wait(for: .listening)
        app.recorder.finishStart()
        await app.settle()

        XCTAssertEqual(app.model.phase, .listening)
        XCTAssertTrue(app.model.isHandsFreeRecording)
        app.press(.enter)
        try await app.wait(for: .success)
        try await app.waitForSession()
        XCTAssertEqual(app.analytics.sessions.map(\.outcome), [.success, .cancelled])
        XCTAssertEqual(app.analytics.sessions.last?.cancellationReason, .escape)
    }

    func testEscapeDiscardsTheRecording() async throws {
        app.press(.handsFree)
        try await app.wait(for: .listening)
        app.press(.escape)
        try await app.wait(for: .canceled)

        XCTAssertEqual(app.model.lastCancellation?.keyLabel, "esc")
        XCTAssertTrue(app.recorder.wasCancelled)
        XCTAssertTrue(app.inserter.texts.isEmpty)
        XCTAssertTrue(app.history.entries.isEmpty)
        XCTAssertNil(app.model.listeningStartedAt)
    }

    func testWindowTilingShortcutLeavesNoTrace() async throws {
        app.holdHandsFree()
        try await app.wait(for: .listening)
        app.pressRightArrow()
        try await app.wait(for: .idle)
        app.releaseHandsFree()
        await app.settle()

        XCTAssertTrue(app.recorder.wasCancelled)
        XCTAssertFalse(app.model.isHandsFreeRecording)
        XCTAssertEqual(app.requestCount, 0)
        XCTAssertTrue(app.analytics.sessions.isEmpty)

        app.press(.handsFree)
        try await app.wait(for: .listening)
    }

    func testAnotherAppsShortcutDoesNotEndARunningRecording() async throws {
        app.press(.handsFree)
        try await app.wait(for: .listening)
        app.holdPushToTalk()
        app.pressRightArrow()
        app.releasePushToTalk()
        await app.settle()
        XCTAssertEqual(app.model.phase, .listening)
    }

    func testControlTapPolishesTheCurrentRecordingOnly() async throws {
        app.press(.handsFree)
        try await app.wait(for: .listening)
        app.press(.control)
        try await app.wait { app.model.sessionInputMode == .promptInput }
        app.press(.enter)
        try await app.wait(for: .success)

        XCTAssertEqual(app.inserter.texts, ["Polished: Fix the flaky test."])
        XCTAssertEqual(app.history.entries.first?.originalTranscription, "Fix the flaky test.")
        XCTAssertEqual(app.settings.inputMode, .dictation, "The default mode does not change")
    }

    func testFailedPolishingInsertsTheOriginalText() async throws {
        app.settings.inputMode = .promptInput
        app.polisher.fails = true
        app.holdPushToTalk()
        try await app.wait(for: .listening)
        app.releasePushToTalk()
        try await app.wait(for: .originalInserted)
        XCTAssertEqual(app.inserter.texts, ["Fix the flaky test."])
    }

    func testFailedInsertionKeepsTheTextInHistory() async throws {
        app.inserter.error = TextInsertionError.targetNotFrontmost
        app.holdPushToTalk()
        try await app.wait(for: .listening)
        app.releasePushToTalk()
        try await app.wait(for: .error(TextInsertionError.targetNotFrontmost.localizedDescription))
        XCTAssertEqual(app.history.entries.map(\.text), ["Fix the flaky test."])
        XCTAssertEqual(app.analytics.sessions.first?.outcome, .insertionFailed)
    }

    func testFailedTranscriptionDeletesTheAudio() async throws {
        app.response = (401, "{}")
        app.holdPushToTalk()
        try await app.wait(for: .listening)
        app.releasePushToTalk()
        try await app.wait(for: .error("Invalid OpenAI API key"))
        try await app.wait { !FileManager.default.fileExists(atPath: self.app.recorder.files[0].path) }
        XCTAssertEqual(app.analytics.sessions.first?.outcome, .transcriptionFailed)
    }

    func testSilenceIsNeverSent() async throws {
        app.recorder.peakPowerDB = -60
        app.holdPushToTalk()
        try await app.wait(for: .listening)
        app.releasePushToTalk()
        try await app.wait(for: .error("No speech detected — canceled"))
        XCTAssertEqual(app.requestCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: app.recorder.files[0].path))
    }

    func testMissingKeyIsReportedBeforeTheUserSpeaks() async throws {
        app.apiKey = nil
        app.holdPushToTalk()
        try await app.wait(for: .error("Add your OpenAI API key in Settings"))
        XCTAssertTrue(app.recorder.files.isEmpty)
    }

    func testPressDuringClipboardRestoreStartsTheNextRecording() async throws {
        app.inserter.holdsReturn = true
        app.press(.handsFree)
        try await app.wait(for: .listening)
        app.press(.enter)
        try await app.wait(for: .success)
        app.press(.handsFree)
        await app.settle()
        XCTAssertEqual(app.recorder.files.count, 1, "The clipboard is not restored yet")

        app.inserter.finishReturn()
        try await app.wait(for: .listening)
        XCTAssertEqual(app.recorder.files.count, 2)
    }

    func testWaitingForTheClipboardIsNotPartOfTheMeasuredTime() async throws {
        app.inserter.holdsReturn = true
        app.holdPushToTalk()
        try await app.wait(for: .listening)
        app.releasePushToTalk()
        try await app.wait(for: .success)
        try await Task.sleep(for: .milliseconds(200))
        app.inserter.finishReturn()
        try await app.waitForSession()
        let usage = try XCTUnwrap(app.analytics.sessions.first)
        XCTAssertLessThan(try XCTUnwrap(usage.insertionDuration), 0.1)
    }

    func testQuittingEndsTheRecording() async throws {
        app.press(.handsFree)
        try await app.wait(for: .listening)
        app.coordinator.shutdown()
        XCTAssertTrue(app.recorder.wasCancelled)
        XCTAssertEqual(app.analytics.sessions.first?.cancellationReason, .applicationTerminated)
    }
}

/// A coordinator with real settings, history and analytics in a temporary place.
@MainActor
private final class TestApp {
    enum Key { case handsFree, escape, enter, control }

    let model = AppModel()
    let settings: AppSettings
    let history: TranscriptionHistoryStore
    let analytics: UsageAnalyticsStore
    let recorder: FakeRecorder
    let inserter = FakeInserter()
    let polisher = FakePolisher()
    var apiKey: String? = "test-key"
    var response = (status: 200, body: #"{"text":"Fix the flaky test.","languages":[{"code":"en"}]}"#)
    private(set) var requestCount = 0
    private(set) var coordinator: AppCoordinator!

    private let hotkey = HotkeyManager()
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let suiteName = "AppCoordinatorTests.\(UUID().uuidString)"

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let settings = AppSettings(defaults: UserDefaults(suiteName: suiteName)!)
        settings.soundsEnabled = false
        settings.usageAnalyticsEnabled = true
        self.settings = settings
        history = TranscriptionHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        analytics = UsageAnalyticsStore(
            fileURL: directory.appendingPathComponent("analytics.json"), isEnabled: { settings.usageAnalyticsEnabled }
        )
        recorder = FakeRecorder(directory: directory)
        coordinator = AppCoordinator(
            model: model, settings: settings, permissions: PermissionManager(),
            history: history, analytics: analytics,
            dependencies: AppCoordinator.Dependencies(
                hotkey: hotkey,
                recorder: recorder,
                mediaPlayback: MediaPlaybackController(playbackState: { nil }, commandSender: { _ in false }),
                transcriber: TranscriptionService(
                    session: StubURLProtocol.session { [weak self] _ in
                        // URLSession calls this on its own thread.
                        DispatchQueue.main.sync {
                            MainActor.assumeIsolated {
                                guard let self else { return (500, Data()) }
                                self.requestCount += 1
                                return (self.response.status, Data(self.response.body.utf8))
                            }
                        }
                    }, retryDelays: []),
                polisher: polisher,
                inserter: inserter,
                loadAPIKey: { [weak self] in self?.apiKey },
                frontmostApplication: { .current }
            )
        )
    }

    func tearDown() {
        recorder.finishStart()
        inserter.finishReturn()
        coordinator.shutdown()
        StubURLProtocol.handler = nil
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }

    func holdPushToTalk() { send(.flagsChanged, 56, [.maskSecondaryFn, .maskShift]) }
    func releasePushToTalk() { send(.flagsChanged, 56, []) }
    func holdHandsFree() { send(.flagsChanged, 59, [.maskSecondaryFn, .maskControl]) }
    func releaseHandsFree() { send(.flagsChanged, 59, []) }
    func pressRightArrow() { send(.keyDown, 124, .maskSecondaryFn) }

    func press(_ key: Key) {
        switch key {
        case .handsFree:
            holdHandsFree()
            releaseHandsFree()
        case .control:
            send(.flagsChanged, 59, .maskControl)
            send(.flagsChanged, 59, [])
        case .escape:
            send(.keyDown, 53, [])
            send(.keyUp, 53, [])
        case .enter:
            send(.keyDown, 36, [])
            send(.keyUp, 36, [])
        }
    }

    func wait(for phase: AppModel.Phase, line: UInt = #line) async throws {
        try await wait(line: line) { self.model.phase == phase }
    }

    /// Waits until the session is over: only then does a hands-free press start a new one.
    func waitForSession(line: UInt = #line) async throws {
        try await wait(line: line) { !self.analytics.sessions.isEmpty && self.inserter.isIdle }
        await settle()
    }

    func wait(line: UInt = #line, until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out; the phase is \(model.phase)", line: line)
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Lets queued callbacks and tasks run when the expected result is that nothing happens.
    func settle() async { try? await Task.sleep(for: .milliseconds(50)) }

    /// The event is only handed to the manager and never posted to the system.
    private func send(_ type: CGEventType, _ keyCode: CGKeyCode, _ flags: CGEventFlags) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: type != .keyUp)!
        event.type = type
        event.flags = flags
        event.timestamp = DispatchTime.now().uptimeNanoseconds
        _ = hotkey.handle(type: type, event: event)
    }
}

@MainActor
private final class FakeRecorder: AudioRecording {
    var onLevelChange: ((Float) -> Void)?
    var peakPowerDB: Float = -12
    var holdsStart = false
    private(set) var files: [URL] = []
    private(set) var wasCancelled = false
    private var isRecording = false
    private var heldStart: CheckedContinuation<Void, Never>?
    private let directory: URL

    init(directory: URL) { self.directory = directory }

    var isStarting: Bool { heldStart != nil }

    func start() async throws {
        if holdsStart { await withCheckedContinuation { heldStart = $0 } }
        try Task.checkCancellation()
        let file = directory.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data([0x01]).write(to: file)
        files.append(file)
        isRecording = true
        wasCancelled = false
    }

    func finishStart() {
        heldStart?.resume()
        heldStart = nil
    }

    func stop() -> RecordingResult? {
        guard isRecording, let file = files.last else { return nil }
        isRecording = false
        return RecordingResult(url: file, duration: 2, peakPowerDB: peakPowerDB)
    }

    func cancel() {
        guard let result = stop() else { return }
        wasCancelled = true
        try? FileManager.default.removeItem(at: result.url)
    }
}

@MainActor
private final class FakeInserter: TextInserting {
    var error: Error?
    var holdsReturn = false
    private(set) var texts: [String] = []
    private var heldReturn: CheckedContinuation<Void, Never>?

    var isIdle: Bool { heldReturn == nil }

    func insert(_ text: String, into target: NSRunningApplication, onDelivered: () -> Void) async throws {
        if let error { throw error }
        texts.append(text)
        onDelivered()
        if holdsReturn { await withCheckedContinuation { heldReturn = $0 } }
    }

    func finishClipboardRestore() {}

    func finishReturn() {
        holdsReturn = false
        heldReturn?.resume()
        heldReturn = nil
    }
}

@MainActor
private final class FakePolisher: PromptPolishing {
    var fails = false

    func polish(_ transcription: String, apiKey: String) async throws -> String {
        if fails { throw PromptPolishingError.unavailable }
        return "Polished: \(transcription)"
    }
}
