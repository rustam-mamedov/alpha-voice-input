import XCTest
import CoreGraphics
@testable import OpenAIVoiceInput

final class OpenAIVoiceInputTests: XCTestCase {
    @MainActor
    func testTranscriptionHistoryPersistsEditsAndDeletes() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("history-test-\(UUID().uuidString)", isDirectory: true)
        let fileURL = directory.appendingPathComponent("transcriptions.json")
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = TranscriptionHistoryStore(fileURL: fileURL)
        let first = try XCTUnwrap(store.add(
            text: "Первый prompt",
            languages: ["ru", "en", "ru"],
            sourceApplication: "iTerm2",
            recordingDuration: 4.2
        ))
        let second = try XCTUnwrap(store.add(text: "Second message"))

        XCTAssertEqual(store.entries.map(\.id), [second.id, first.id])
        XCTAssertEqual(store.entries.last?.languages, ["en", "ru"])

        store.update(id: first.id, text: "Исправленный prompt")
        let reloaded = TranscriptionHistoryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.entries.first?.id, second.id)
        XCTAssertEqual(reloaded.entries.last?.text, "Исправленный prompt")
        XCTAssertNotNil(reloaded.entries.last?.updatedAt)

        reloaded.delete(id: second.id)
        XCTAssertEqual(reloaded.entries.map(\.id), [first.id])
    }

    @MainActor
    func testUsageAnalyticsPersistsWithoutDictatedText() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("analytics-test-\(UUID().uuidString)", isDirectory: true)
        let fileURL = directory.appendingPathComponent("usage-analytics.json")
        defer { try? FileManager.default.removeItem(at: directory) }

        let historyEntry = TranscriptionEntry(
            text: "PRIVATE DICTATED CONTENT MUST NEVER BE EXPORTED",
            languages: ["en"],
            sourceApplication: "Terminal",
            sourceBundleIdentifier: "com.apple.Terminal",
            recordingDuration: 4.5
        )
        let store = UsageAnalyticsStore(fileURL: fileURL)
        store.backfill(from: [historyEntry])
        store.backfill(from: [historyEntry])
        store.recordInteraction(.historyOpened)

        XCTAssertEqual(store.sessions.count, 1)
        XCTAssertEqual(store.sessions.first?.characterCount, historyEntry.text.count)
        XCTAssertEqual(store.sessions.first?.wordCount, 7)

        let export = String(decoding: try store.exportData(), as: UTF8.self)
        XCTAssertFalse(export.contains(historyEntry.text))
        XCTAssertFalse(export.contains("sk-test-secret-key"))
        XCTAssertTrue(export.contains("com.apple.Terminal"))

        let reloaded = UsageAnalyticsStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.sessions.map(\.id), store.sessions.map(\.id))
        XCTAssertEqual(reloaded.sessions.map(\.outcome), store.sessions.map(\.outcome))
        XCTAssertEqual(reloaded.sessions.map(\.characterCount), store.sessions.map(\.characterCount))
        XCTAssertEqual(reloaded.interactions.map(\.id), store.interactions.map(\.id))
        XCTAssertEqual(reloaded.interactions.map(\.kind), store.interactions.map(\.kind))
    }

    @MainActor
    func testUsageAnalyticsRespectsOptOutAndClearDoesNotBackfillAgain() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("analytics-optout-\(UUID().uuidString)", isDirectory: true)
        let fileURL = directory.appendingPathComponent("usage-analytics.json")
        defer { try? FileManager.default.removeItem(at: directory) }

        var enabled = false
        let store = UsageAnalyticsStore(fileURL: fileURL, isEnabled: { enabled })
        let session = UsageSessionRecord(
            startedAt: Date(),
            mode: .pushToTalk,
            outcome: .success,
            characterCount: 20,
            wordCount: 4
        )
        store.record(session)
        store.recordInteraction(.settingsOpened)
        XCTAssertTrue(store.sessions.isEmpty)
        XCTAssertTrue(store.interactions.isEmpty)

        enabled = true
        let historyEntry = TranscriptionEntry(text: "Backfill once")
        store.backfill(from: [historyEntry])
        XCTAssertEqual(store.sessions.count, 1)
        store.deleteAll()
        store.backfill(from: [historyEntry])
        XCTAssertTrue(store.sessions.isEmpty)
    }

    func testUsageSnapshotSeparatesHistoricalBackfillFromSuccessRate() {
        let now = Date()
        let historical = UsageSessionRecord(
            startedAt: now,
            mode: .unknown,
            outcome: .success,
            characterCount: 400,
            wordCount: 70,
            isBackfilled: true
        )
        let trackedFailure = UsageSessionRecord(
            startedAt: now,
            mode: .handsFree,
            outcome: .insertionFailed
        )
        let snapshot = UsageInsightsSnapshot(
            sessions: [historical, trackedFailure],
            interactions: []
        )

        XCTAssertEqual(snapshot.successfulDictations, 1)
        XCTAssertEqual(snapshot.instrumentedSessions.count, 1)
        XCTAssertEqual(snapshot.successRate, 0)
        XCTAssertEqual(snapshot.estimatedTypingMinutesSaved, 2)
    }

    func testTerminalAppsAlwaysUseClipboardPaste() {
        XCTAssertTrue(TextInsertionService.prefersClipboardPaste(bundleIdentifier: "com.googlecode.iterm2"))
        XCTAssertTrue(TextInsertionService.prefersClipboardPaste(bundleIdentifier: "com.apple.Terminal"))
        XCTAssertTrue(TextInsertionService.prefersClipboardPaste(bundleIdentifier: "com.mitchellh.ghostty"))
        XCTAssertTrue(TextInsertionService.prefersClipboardPaste(bundleIdentifier: "com.cmuxterm.app"))
        XCTAssertTrue(TextInsertionService.prefersClipboardPaste(bundleIdentifier: "com.jetbrains.intellij"))
        XCTAssertTrue(TextInsertionService.prefersClipboardPaste(bundleIdentifier: "com.jetbrains.pycharm"))
        XCTAssertTrue(TextInsertionService.prefersClipboardPaste(bundleIdentifier: "com.google.android.studio"))
        XCTAssertTrue(TextInsertionService.requiresDirectPIDPaste(bundleIdentifier: "com.googlecode.iterm2"))
        XCTAssertTrue(TextInsertionService.requiresDirectPIDPaste(bundleIdentifier: "com.cmuxterm.app"))
        XCTAssertFalse(TextInsertionService.requiresDirectPIDPaste(bundleIdentifier: "com.google.Chrome"))
        XCTAssertFalse(TextInsertionService.requiresDirectPIDPaste(bundleIdentifier: "com.apple.Safari"))
        XCTAssertFalse(TextInsertionService.prefersClipboardPaste(bundleIdentifier: "com.apple.Notes"))
        XCTAssertFalse(TextInsertionService.prefersClipboardPaste(bundleIdentifier: nil))
    }

    func testBrowsersUseForegroundClipboardPasteForWebEditors() {
        let browserBundleIdentifiers = [
            "com.google.Chrome",
            "com.google.Chrome.canary",
            "com.apple.Safari",
            "com.microsoft.edgemac",
            "com.brave.Browser",
            "company.thebrowser.Browser",
            "org.mozilla.firefox"
        ]

        for bundleIdentifier in browserBundleIdentifiers {
            XCTAssertTrue(
                TextInsertionService.prefersClipboardPaste(bundleIdentifier: bundleIdentifier),
                "Expected clipboard paste for \(bundleIdentifier)"
            )
            XCTAssertTrue(TextInsertionService.isBrowser(bundleIdentifier: bundleIdentifier))
            XCTAssertFalse(TextInsertionService.requiresDirectPIDPaste(bundleIdentifier: bundleIdentifier))
        }
    }

    @MainActor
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

    @MainActor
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
            commandSender: { commands.append($0); return true }
        )

        let didPause = await controller.pauseIfPlaying()
        XCTAssertFalse(didPause)
        await controller.resumeIfNeeded()

        XCTAssertTrue(commands.isEmpty)
    }

    @MainActor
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
            commandSender: { commands.append($0); return true }
        )

        let didPause = await controller.pauseIfPlaying()
        XCTAssertFalse(didPause)
        await controller.resumeIfNeeded()
        XCTAssertTrue(commands.isEmpty)
    }

    @MainActor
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

    func testPushToTalkRequiresFnAndShiftTogether() {
        XCTAssertFalse(HotkeyManager.isPushToTalkActive(flags: []))
        XCTAssertFalse(HotkeyManager.isPushToTalkActive(flags: .maskSecondaryFn))
        XCTAssertFalse(HotkeyManager.isPushToTalkActive(flags: .maskShift))
        XCTAssertTrue(HotkeyManager.isPushToTalkActive(flags: [.maskSecondaryFn, .maskShift]))
        XCTAssertFalse(HotkeyManager.isPushToTalkActive(flags: [.maskSecondaryFn, .maskShift, .maskControl]))
    }

    func testHandsFreeToggleRequiresFnAndControlTogether() {
        XCTAssertFalse(HotkeyManager.isHandsFreeToggleActive(flags: []))
        XCTAssertFalse(HotkeyManager.isHandsFreeToggleActive(flags: .maskSecondaryFn))
        XCTAssertFalse(HotkeyManager.isHandsFreeToggleActive(flags: .maskControl))
        XCTAssertTrue(HotkeyManager.isHandsFreeToggleActive(flags: [.maskSecondaryFn, .maskControl]))
        XCTAssertFalse(HotkeyManager.isHandsFreeToggleActive(flags: [.maskSecondaryFn, .maskControl, .maskShift]))
    }

    func testCustomShortcutMatchesItsKeyAndExactModifiers() {
        let shortcut = HotkeyShortcut(
            modifiers: [.command, .shift],
            keyCode: 2,
            keyLabel: "D"
        )

        XCTAssertTrue(shortcut.matches(flags: [.maskCommand, .maskShift], keyCode: 2))
        XCTAssertFalse(shortcut.matches(flags: [.maskCommand], keyCode: 2))
        XCTAssertFalse(shortcut.matches(flags: [.maskCommand, .maskShift, .maskAlternate], keyCode: 2))
        XCTAssertFalse(shortcut.matches(flags: [.maskCommand, .maskShift], keyCode: 3))
        XCTAssertEqual(shortcut.compactDisplayString, "⇧ ⌘ D")
    }

    func testUnsafeShortcutsAreRejected() {
        XCTAssertNotNil(HotkeyShortcut(modifiers: [.command]).validationMessage)
        XCTAssertNotNil(HotkeyShortcut(modifiers: [], keyCode: 2, keyLabel: "D").validationMessage)
        XCTAssertNotNil(HotkeyShortcut(modifiers: [.command], keyCode: 53, keyLabel: "Esc").validationMessage)
        XCTAssertNil(HotkeyShortcut(modifiers: [.control, .option]).validationMessage)
        XCTAssertNil(HotkeyShortcut(modifiers: [.command], keyCode: 2, keyLabel: "D").validationMessage)
        XCTAssertNil(HotkeyShortcut(modifiers: [], keyCode: 96, keyLabel: "F5").validationMessage)
        XCTAssertNotNil(HotkeyShortcut(modifiers: [], keyCode: 123, keyLabel: "←").validationMessage)
    }

    @MainActor
    func testCustomShortcutsPersistInSettings() {
        let suiteName = "shortcut-settings-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let customPushToTalk = HotkeyShortcut(modifiers: [.control, .option], keyCode: 49, keyLabel: "Space")
        let customHandsFree = HotkeyShortcut(modifiers: [.command, .shift], keyCode: 2, keyLabel: "D")
        let settings = AppSettings(defaults: defaults)
        settings.pushToTalkShortcut = customPushToTalk
        settings.handsFreeShortcut = customHandsFree

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.pushToTalkShortcut, customPushToTalk)
        XCTAssertEqual(reloaded.handsFreeShortcut, customHandsFree)
    }

    func testEscapeKeyCodeIsRecognizedForHandsFreeCancellation() {
        XCTAssertTrue(HotkeyManager.isEscapeKeyCode(53))
        XCTAssertFalse(HotkeyManager.isEscapeKeyCode(36))
        XCTAssertFalse(HotkeyManager.isEscapeKeyCode(49))
    }

    func testBothEnterKeysAreRecognizedForHandsFreeFinish() {
        XCTAssertTrue(HotkeyManager.isEnterKeyCode(36))
        XCTAssertTrue(HotkeyManager.isEnterKeyCode(76))
        XCTAssertFalse(HotkeyManager.isEnterKeyCode(53))
        XCTAssertFalse(HotkeyManager.isEnterKeyCode(49))
    }

    func testAutoDetectDoesNotForceLanguage() {
        var form = TranscriptionService.makeForm(
            fileData: Data([0x01, 0x02]), filename: "test.m4a",
            languageMode: .auto, smartCleanup: false, boundary: "TEST"
        )
        form.finish()
        let body = String(decoding: form.data, as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"model\"\r\n\r\ngpt-transcribe"))
        XCTAssertFalse(body.contains("languages[]"))
        XCTAssertFalse(body.contains("name=\"language\""))
        XCTAssertTrue(body.contains("Preserve each spoken language exactly"))
        XCTAssertTrue(body.contains("without translation or paraphrase"))
    }

    func testForcedLanguagesAreExplicitHints() {
        XCTAssertTrue(body(for: .russian).contains("name=\"languages[]\"\r\n\r\nru"))
        XCTAssertTrue(body(for: .english).contains("name=\"languages[]\"\r\n\r\nen"))
    }

    func testSmartCleanupStillForbidsTranslation() {
        let body = makeBody(mode: .auto, smartCleanup: true)
        XCTAssertTrue(body.contains("natural punctuation"))
        XCTAssertTrue(body.contains("do not translate, paraphrase"))
    }

    func testMultilingualResponseDecodesWithoutChangingText() throws {
        let json = #"{"text":"Добавь новый endpoint в trading service.","languages":[{"code":"ru"},{"code":"en"}]}"#
        let result = try JSONDecoder().decode(TranscriptionResult.self, from: Data(json.utf8))
        XCTAssertEqual(result.text, "Добавь новый endpoint в trading service.")
        XCTAssertEqual(result.languages?.map(\.code), ["ru", "en"])
    }

    func testSilenceAndShortRecordingsAreRejected() {
        XCTAssertFalse(RecordingResult.isMeaningful(duration: 0.2, peakPowerDB: -10))
        XCTAssertFalse(RecordingResult.isMeaningful(duration: 1.0, peakPowerDB: -60))
        XCTAssertTrue(RecordingResult.isMeaningful(duration: 0.8, peakPowerDB: -20))
    }

    func testMultipartContainsM4AFileMetadataAndClosingBoundary() {
        let body = makeBody(mode: .auto, smartCleanup: false)
        XCTAssertTrue(body.contains("filename=\"voice.m4a\""))
        XCTAssertTrue(body.contains("Content-Type: audio/mp4"))
        XCTAssertTrue(body.hasSuffix("--TEST--\r\n"))
    }

    private func body(for mode: LanguageMode) -> String {
        makeBody(mode: mode, smartCleanup: false)
    }

    private func makeBody(mode: LanguageMode, smartCleanup: Bool) -> String {
        var form = TranscriptionService.makeForm(
            fileData: Data([0x01]), filename: "voice.m4a",
            languageMode: mode, smartCleanup: smartCleanup, boundary: "TEST"
        )
        form.finish()
        return String(decoding: form.data, as: UTF8.self)
    }
}
