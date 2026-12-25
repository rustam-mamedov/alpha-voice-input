import XCTest

@testable import AlphaVoiceInput

final class AuraOverlayTests: XCTestCase {
    func testCanceledPhaseIsVisibleAndClearlyTitled() {
        XCTAssertEqual(AppModel.Phase.canceled.title, "Canceled")
        XCTAssertEqual(AppModel.Phase.canceled.symbolName, "xmark.circle")
        XCTAssertTrue(AppModel.Phase.canceled.showsOverlay)
        XCTAssertGreaterThan(AppModel.canceledDisplayDuration, 1)
        XCTAssertLessThan(AppModel.canceledDisplayDuration, 3)
    }

    func testCancellationKeycapMatchesHowTheSessionWasCanceled() {
        let shortcut = HotkeyShortcut.defaultHandsFree
        func label(_ reason: UsageCancellationReason) -> String {
            AppModel.CancellationSummary.keyLabel(for: reason, handsFreeShortcut: shortcut)
        }
        XCTAssertEqual(label(.escape), "esc")
        XCTAssertEqual(label(.enterDuringStartup), "⏎")
        XCTAssertEqual(label(.shortcutToggle), shortcut.compactDisplayString)
    }

    func testEachCancellationIsDistinctSoItsCountdownRestarts() {
        let first = AppModel.CancellationSummary(elapsed: 3, keyLabel: "esc")
        let second = AppModel.CancellationSummary(
            elapsed: 3, keyLabel: "esc", canceledAt: first.canceledAt.addingTimeInterval(0.5))
        XCTAssertNotEqual(first, second)
        XCTAssertLessThanOrEqual(abs(first.canceledAt.timeIntervalSinceNow), 1)
    }

    func testHiddenIdleOverlayNeverRunsTheAnimationClock() {
        XCTAssertFalse(presentation(.idle, mode: .dictation, handsFree: false).isAnimated)
        XCTAssertFalse(presentation(.idle, mode: .promptInput, handsFree: true).isAnimated)
        XCTAssertTrue(presentation(.listening, mode: .dictation, handsFree: false).isAnimated)
    }

    func testHandsFreeDictationShowsModeToggleAndEveryKeyboardHint() {
        let aura = presentation(.listening, mode: .dictation, handsFree: true)
        XCTAssertEqual(aura.tone, .dictation)
        XCTAssertEqual(aura.title, "Dictation")
        XCTAssertEqual(aura.subtitle, "Typed exactly as you say it")
        XCTAssertEqual(aura.glyph, .voice)
        XCTAssertEqual(aura.accessory, .modeToggle)
        XCTAssertEqual(aura.hints.map(\.key), ["⏎", "esc", "⌃"])
        XCTAssertEqual(aura.hints.map(\.label), ["Insert", "Cancel", "Switch to Prompt"])
        XCTAssertEqual(aura.hints.filter(\.isModeSwitch).map(\.key), ["⌃"])
        XCTAssertEqual(aura.hints.map(\.spokenKey), ["Return", "Escape", "Control"])
        XCTAssertTrue(aura.showsLiveTimer)
        XCTAssertTrue(aura.isAnimated)
        XCTAssertNil(aura.canceledElapsed)
    }

    func testHandsFreePromptInputExplainsPolishingAndTheWayBack() {
        let aura = presentation(.listening, mode: .promptInput, handsFree: true)
        XCTAssertEqual(aura.tone, .prompt)
        XCTAssertEqual(aura.title, "Prompt input")
        XCTAssertEqual(aura.subtitle, "AI polishes it into a clear prompt")
        XCTAssertEqual(aura.accessory, .modeToggle)
        XCTAssertEqual(aura.hints.map(\.label), ["Polish & insert", "Cancel", "Back to Dictation"])
    }

    func testPushToTalkOffersNeitherModeSwitchNorCancel() {
        let aura = presentation(.listening, mode: .dictation, handsFree: false, pushToTalk: "fn ⇧")
        XCTAssertEqual(aura.accessory, .modeBadge)
        XCTAssertEqual(aura.hints, [AuraPresentation.Hint(key: "fn ⇧", label: "Release to insert")])
        XCTAssertEqual(aura.hints.first?.spokenKey, "Function Shift")
        XCTAssertEqual(AuraPresentation.Hint(key: "⌥ ⌘ Space", label: "").spokenKey, "Option Command Space")
        XCTAssertEqual(
            presentation(.listening, mode: .promptInput, handsFree: false, pushToTalk: "fn ⇧").hints.map(\.label),
            ["Release to polish & insert"]
        )
    }

    func testCanceledShowsDiscardedAudioAndTheStruckRecordingLength() {
        let aura = presentation(
            .canceled,
            mode: .promptInput,
            handsFree: false,
            cancellation: AppModel.CancellationSummary(elapsed: 9.7, keyLabel: "esc")
        )
        XCTAssertEqual(aura.tone, .canceled)
        XCTAssertEqual(aura.title, "Canceled")
        XCTAssertEqual(aura.subtitle, "Audio deleted · nothing sent or inserted")
        XCTAssertEqual(aura.glyph, .cancel)
        XCTAssertEqual(aura.accessory, .cancelKey("esc"))
        XCTAssertEqual(aura.canceledElapsed, "0:09")
        XCTAssertTrue(aura.hints.isEmpty)
        XCTAssertFalse(aura.showsLiveTimer)
        XCTAssertFalse(aura.isAnimated)
    }

    func testCancelingBeforeListeningHasNoRecordingLength() {
        let aura = presentation(
            .canceled,
            mode: .dictation,
            handsFree: false,
            cancellation: AppModel.CancellationSummary(elapsed: nil, keyLabel: "⏎")
        )
        XCTAssertNil(aura.canceledElapsed)
        XCTAssertEqual(aura.accessory, .cancelKey("⏎"))
    }

    func testProcessingKeepsTheSessionToneWithoutHintsOrControls() {
        let transcribing = presentation(.transcribing, mode: .promptInput, handsFree: true)
        XCTAssertEqual(transcribing.tone, .prompt)
        XCTAssertEqual(transcribing.glyph, .spinner)
        XCTAssertEqual(transcribing.accessory, .none)
        XCTAssertTrue(transcribing.hints.isEmpty)
        XCTAssertTrue(transcribing.isAnimated)
        XCTAssertFalse(transcribing.showsLiveTimer)

        XCTAssertEqual(presentation(.polishing, mode: .promptInput, handsFree: false).glyph, .symbol("sparkles"))
        XCTAssertEqual(presentation(.transcribing, mode: .dictation, handsFree: false).tone, .dictation)
    }

    func testConfirmationsAllowTheNextRecordingButWorkInProgressAndErrorsDoNot() {
        for phase: AppModel.Phase in [.idle, .canceled, .success, .originalInserted] {
            XCTAssertTrue(phase.allowsNewRecording, "\(phase)")
        }
        for phase: AppModel.Phase in [.listening, .transcribing, .polishing, .error("Microphone unavailable")] {
            XCTAssertFalse(phase.allowsNewRecording, "\(phase)")
        }
    }

    func testInsertedStaysUpForItsFullDurationCountedFromDelivery() {
        // Shown at delivery; the clipboard restore already used part of the time.
        XCTAssertEqual(AppModel.remainingDisplayTime(0.8, shownFor: 0.7), 0.1, accuracy: 0.0001)
        XCTAssertEqual(AppModel.remainingDisplayTime(3, shownFor: 0.35), 2.65, accuracy: 0.0001)
        XCTAssertEqual(AppModel.remainingDisplayTime(0.8, shownFor: 2), 0)
        XCTAssertEqual(AppModel.remainingDisplayTime(0.8, shownFor: -60), 0.8, "A clock jump must not extend it")
    }

    func testOutcomesUseDistinctTonesAndStayStill() {
        XCTAssertEqual(presentation(.success, mode: .dictation, handsFree: false).tone, .success)
        XCTAssertEqual(presentation(.originalInserted, mode: .promptInput, handsFree: false).tone, .notice)
        let error = presentation(.error("Microphone unavailable"), mode: .dictation, handsFree: true)
        XCTAssertEqual(error.tone, .error)
        XCTAssertEqual(error.title, "Microphone unavailable")
        XCTAssertEqual(error.subtitle, "", "Error messages explain themselves; a generic hint would mislead")
        XCTAssertTrue(error.hints.isEmpty)
        XCTAssertFalse(error.isAnimated)
    }

    func testElapsedTextUsesMinutesAndSeconds() {
        XCTAssertEqual(AuraPresentation.elapsedText(0), "0:00")
        XCTAssertEqual(AuraPresentation.elapsedText(7.9), "0:07")
        XCTAssertEqual(AuraPresentation.elapsedText(65), "1:05")
        XCTAssertEqual(AuraPresentation.elapsedText(600), "10:00")
        XCTAssertEqual(AuraPresentation.elapsedText(-3), "0:00")
    }

    private func presentation(
        _ phase: AppModel.Phase,
        mode: InputMode,
        handsFree: Bool,
        pushToTalk: String = "fn ⇧",
        cancellation: AppModel.CancellationSummary? = nil
    ) -> AuraPresentation {
        AuraPresentation(
            phase: phase,
            mode: mode,
            isHandsFree: handsFree,
            pushToTalkShortcut: pushToTalk,
            cancellation: cancellation
        )
    }
}
