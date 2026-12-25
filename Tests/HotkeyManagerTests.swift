import CoreGraphics
import XCTest

@testable import AlphaVoiceInput

@MainActor
final class HotkeyManagerTests: XCTestCase {
    func testStandaloneLeftAndRightControlTapsRepeat() {
        var gesture = ControlTapGesture()
        for (index, key) in [Int64(59), 59, 62, 62].enumerated() {
            let time = Double(index)
            XCTAssertFalse(
                gesture.handle(type: .flagsChanged, keyCode: key, flags: .maskControl, time: time, enabled: true))
            XCTAssertTrue(
                gesture.handle(type: .flagsChanged, keyCode: key, flags: [], time: time + 0.15, enabled: true))
        }
    }

    func testOtherModifiersKeysAndMouseGesturesCancelTap() {
        let interruptions: [(CGEventType, Int64, CGEventFlags)] =
            [
                (.keyDown, 8, .maskControl), (.keyUp, 8, .maskControl),
                (.flagsChanged, 56, [.maskControl, .maskShift]),
                (.flagsChanged, 63, [.maskControl, .maskSecondaryFn]),
                (.flagsChanged, 62, .maskControl),
            ] + ControlTapGesture.mouseEventTypes.map { ($0, Int64(0), CGEventFlags.maskControl) }
        for (type, key, flags) in interruptions {
            var gesture = ControlTapGesture()
            XCTAssertFalse(
                gesture.handle(type: .flagsChanged, keyCode: 59, flags: .maskControl, time: 0, enabled: true))
            XCTAssertFalse(gesture.handle(type: type, keyCode: key, flags: flags, time: 0.1, enabled: true))
            XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: 59, flags: [], time: 0.2, enabled: true))
            let release: CGEventType?
            switch type {
            case .keyDown: release = .keyUp
            case .leftMouseDown, .leftMouseDragged: release = .leftMouseUp
            case .rightMouseDown, .rightMouseDragged: release = .rightMouseUp
            case .otherMouseDown, .otherMouseDragged: release = .otherMouseUp
            default: release = nil
            }
            if let release {
                XCTAssertFalse(gesture.handle(type: release, keyCode: key, flags: [], time: 0.3, enabled: true))
            }
            // The next genuine tap should still work after an interrupted gesture.
            XCTAssertFalse(
                gesture.handle(type: .flagsChanged, keyCode: 59, flags: .maskControl, time: 1, enabled: true))
            XCTAssertTrue(gesture.handle(type: .flagsChanged, keyCode: 59, flags: [], time: 1.1, enabled: true))
        }
    }

    func testLongHoldMismatchedReleaseAndDisabledPressDoNotToggle() {
        var gesture = ControlTapGesture()
        XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: 59, flags: .maskControl, time: 0, enabled: true))
        XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: 59, flags: [], time: 1, enabled: true))
        XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: 59, flags: .maskControl, time: 2, enabled: true))
        XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: 62, flags: [], time: 2.1, enabled: true))
        XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: 59, flags: .maskControl, time: 3, enabled: false))
        XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: 59, flags: [], time: 3.1, enabled: true))
    }

    func testDefaultStartChordReleaseDoesNotToggleInEitherOrder() async {
        for releaseFnFirst in [true, false] {
            let manager = HotkeyManager()
            var starts = 0
            var modeToggles = 0
            manager.onHandsFreeToggle = {
                starts += 1
                manager.controlTapSwitchesInputMode = true
            }
            manager.onInputModeToggle = { modeToggles += 1 }
            XCTAssertTrue(route(manager, .flagsChanged, 63, .maskSecondaryFn, 0))
            XCTAssertTrue(route(manager, .flagsChanged, 59, [.maskSecondaryFn, .maskControl], 0.1))
            await flushCallbacks()
            XCTAssertEqual(starts, 1)
            if releaseFnFirst {
                XCTAssertTrue(route(manager, .flagsChanged, 63, .maskControl, 0.2))
                XCTAssertTrue(route(manager, .flagsChanged, 59, [], 0.3))
            } else {
                XCTAssertTrue(route(manager, .flagsChanged, 59, .maskSecondaryFn, 0.2))
                XCTAssertTrue(route(manager, .flagsChanged, 63, [], 0.3))
            }
            await flushCallbacks()
            XCTAssertEqual(modeToggles, 0)
            XCTAssertTrue(route(manager, .flagsChanged, 59, .maskControl, 1))
            XCTAssertTrue(route(manager, .flagsChanged, 59, [], 1.1))
            await flushCallbacks()
            XCTAssertEqual(modeToggles, 1)
        }
    }

    func testFnPressedAfterControlDoesNotToggleOnRelease() async {
        let manager = HotkeyManager()
        var modeToggles = 0
        manager.controlTapSwitchesInputMode = true
        manager.onInputModeToggle = { modeToggles += 1 }
        _ = route(manager, .flagsChanged, 59, .maskControl, 0)
        _ = route(manager, .flagsChanged, 63, [.maskControl, .maskSecondaryFn], 0.1)
        _ = route(manager, .flagsChanged, 63, .maskControl, 0.2)
        _ = route(manager, .flagsChanged, 59, [], 0.3)
        await flushCallbacks()
        XCTAssertEqual(modeToggles, 0)
    }

    func testControlCAndControlClickPassThroughWithoutSwitching() async {
        let manager = HotkeyManager()
        manager.controlTapSwitchesInputMode = true
        var modeToggles = 0
        manager.onInputModeToggle = { modeToggles += 1 }
        _ = route(manager, .flagsChanged, 59, .maskControl, 0)
        XCTAssertTrue(route(manager, .keyDown, 8, .maskControl, 0.1))
        XCTAssertTrue(route(manager, .keyUp, 8, .maskControl, 0.2))
        _ = route(manager, .flagsChanged, 59, [], 0.3)
        _ = route(manager, .flagsChanged, 59, .maskControl, 1)
        XCTAssertTrue(route(manager, .rightMouseDown, 0, .maskControl, 1.1))
        XCTAssertTrue(route(manager, .rightMouseUp, 0, .maskControl, 1.2))
        _ = route(manager, .flagsChanged, 59, [], 1.3)
        await flushCallbacks()
        XCTAssertEqual(modeToggles, 0)
    }

    func testKeyFirstAndMouseFirstControlChordsDoNotSwitchAndRecover() async {
        let heldInputs: [(CGEventType, CGEventType, Int64)] = [
            (.keyDown, .keyUp, 8),
            (.leftMouseDown, .leftMouseUp, 0),
            (.rightMouseDown, .rightMouseUp, 0),
            (.otherMouseDown, .otherMouseUp, 0),
        ]
        for initiallyListening in [false, true] {
            for (down, up, key) in heldInputs {
                let manager = HotkeyManager()
                var toggles = 0
                manager.onInputModeToggle = { toggles += 1 }
                manager.controlTapSwitchesInputMode = initiallyListening
                XCTAssertTrue(route(manager, down, key, [], 0))
                manager.controlTapSwitchesInputMode = true
                XCTAssertTrue(route(manager, .flagsChanged, 59, .maskControl, 0.1))
                XCTAssertTrue(route(manager, .flagsChanged, 59, [], 0.2))
                await flushCallbacks()
                XCTAssertEqual(toggles, 0)
                XCTAssertTrue(route(manager, up, key, [], 0.3))
                _ = route(manager, .flagsChanged, 59, .maskControl, 1)
                _ = route(manager, .flagsChanged, 59, [], 1.1)
                await flushCallbacks()
                XCTAssertEqual(toggles, 1)
            }
        }
    }

    func testDisabledAndShortcutCaptureContextsNeverSwitchModes() async {
        let manager = HotkeyManager()
        var toggles = 0
        manager.onInputModeToggle = { toggles += 1 }
        _ = route(manager, .flagsChanged, 59, .maskControl, 0)
        _ = route(manager, .flagsChanged, 59, [], 0.1)
        manager.controlTapSwitchesInputMode = true
        manager.isSuspended = true
        _ = route(manager, .flagsChanged, 59, .maskControl, 1)
        _ = route(manager, .flagsChanged, 59, [], 1.1)
        manager.isSuspended = false
        await flushCallbacks()
        XCTAssertEqual(toggles, 0)
        _ = route(manager, .flagsChanged, 59, .maskControl, 2)
        _ = route(manager, .flagsChanged, 59, [], 2.1)
        await flushCallbacks()
        XCTAssertEqual(toggles, 1)
    }

    func testQueuedToggleCannotCrossListeningSessions() async {
        let manager = HotkeyManager()
        var toggles = 0
        manager.controlTapSwitchesInputMode = true
        manager.onInputModeToggle = { toggles += 1 }
        _ = route(manager, .flagsChanged, 59, .maskControl, 0)
        _ = route(manager, .flagsChanged, 59, [], 0.1)
        manager.controlTapSwitchesInputMode = false
        manager.controlTapSwitchesInputMode = true
        await flushCallbacks()
        XCTAssertEqual(toggles, 0)
        _ = route(manager, .flagsChanged, 59, .maskControl, 1)
        _ = route(manager, .flagsChanged, 59, [], 1.1)
        await flushCallbacks()
        XCTAssertEqual(toggles, 1)
    }

    func testTapDisableStopAndShortcutChangesInvalidatePendingTap() async {
        for interruption in 0..<3 {
            let manager = HotkeyManager()
            var toggles = 0
            manager.controlTapSwitchesInputMode = true
            manager.onInputModeToggle = { toggles += 1 }
            _ = route(manager, .flagsChanged, 59, .maskControl, 0)
            if interruption == 0 { _ = route(manager, .tapDisabledByTimeout, 0, [], 0.05) }
            if interruption == 1 { manager.stop() }
            if interruption == 2 { manager.handsFreeShortcut = HotkeyShortcut(modifiers: [.option, .command]) }
            _ = route(manager, .flagsChanged, 59, [], 0.1)
            await flushCallbacks()
            XCTAssertEqual(toggles, 0)
        }
    }

    func testEnterAndEscapeRemainConsumedAndKeepTheirActions() async {
        for key in [Int64(36), 76, 53] {
            let manager = HotkeyManager()
            manager.controlTapSwitchesInputMode = true
            manager.enterFinishesHandsFree = true
            manager.escapeCancelsHandsFree = true
            var finished = 0
            var cancelled = 0
            var toggles = 0
            manager.onHandsFreeFinish = { finished += 1 }
            manager.onHandsFreeCancel = { cancelled += 1 }
            manager.onInputModeToggle = { toggles += 1 }
            _ = route(manager, .flagsChanged, 59, .maskControl, 0)
            XCTAssertFalse(route(manager, .keyDown, key, .maskControl, 0.1))
            XCTAssertFalse(route(manager, .keyUp, key, .maskControl, 0.2))
            _ = route(manager, .flagsChanged, 59, [], 0.3)
            await flushCallbacks()
            XCTAssertEqual(finished, key == 53 ? 0 : 1)
            XCTAssertEqual(cancelled, key == 53 ? 1 : 0)
            XCTAssertEqual(toggles, 0)
        }
    }

    func testCustomHandsFreeShortcutAndRepeatedModeTaps() async {
        let manager = HotkeyManager()
        manager.handsFreeShortcut = HotkeyShortcut(modifiers: [.control], keyCode: 2, keyLabel: "D")
        var starts = 0
        var toggles = 0
        manager.onHandsFreeToggle = {
            starts += 1
            manager.controlTapSwitchesInputMode = true
        }
        manager.onInputModeToggle = { toggles += 1 }
        _ = route(manager, .flagsChanged, 59, .maskControl, 0)
        XCTAssertFalse(route(manager, .keyDown, 2, .maskControl, 0.1))
        XCTAssertFalse(route(manager, .keyUp, 2, .maskControl, 0.2))
        await flushCallbacks()
        _ = route(manager, .flagsChanged, 59, [], 0.3)
        await flushCallbacks()
        XCTAssertEqual(starts, 1)
        XCTAssertEqual(toggles, 0)
        for index in 1...3 {
            _ = route(manager, .flagsChanged, 62, .maskControl, Double(index))
            _ = route(manager, .flagsChanged, 62, [], Double(index) + 0.1)
        }
        await flushCallbacks()
        XCTAssertEqual(toggles, 3)
    }

    func testFinalModeKeepsCapturedLanguageCleanupAndSavedDefault() {
        let name = "mode-toggle-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        for defaultMode in InputMode.allCases {
            let settings = AppSettings(defaults: defaults)
            settings.inputMode = defaultMode
            settings.smartCleanup = true
            settings.languageMode = .russian
            var configuration = DictationConfiguration(settings: settings)
            settings.smartCleanup = false
            settings.languageMode = .english
            configuration.toggleInputMode()
            XCTAssertEqual(configuration.inputMode, defaultMode == .dictation ? .promptInput : .dictation)
            XCTAssertEqual(configuration.smartCleanup, configuration.inputMode == .dictation)
            XCTAssertEqual(configuration.languageMode, .russian)
            XCTAssertEqual(settings.inputMode, defaultMode)
            configuration.toggleInputMode()
            XCTAssertEqual(configuration.inputMode, defaultMode)
            XCTAssertEqual(DictationConfiguration(settings: settings).inputMode, defaultMode)
        }
    }

    func testMissedKeyUpIsReportedWhenTheTapRecovers() async {
        let keyboard = Keyboard()
        let manager = HotkeyManager(isShortcutHeld: { _ in keyboard.isShortcutHeld })
        var events: [String] = []
        manager.onKeyDown = { events.append("down") }
        manager.onKeyUp = { events.append("up") }
        route(manager, .flagsChanged, 56, [.maskSecondaryFn, .maskShift], 0)
        route(manager, .tapDisabledByTimeout, 0, [], 0.1)
        await flushCallbacks()
        XCTAssertEqual(events, ["down"], "Still held, so the recording goes on")

        keyboard.isShortcutHeld = false
        route(manager, .tapDisabledByTimeout, 0, [], 0.2)
        await flushCallbacks()
        XCTAssertEqual(events, ["down", "up"])
    }

    func testStoppingOrChangingTheShortcutReleasesPushToTalk() async {
        for interruption in [
            { (manager: HotkeyManager) in manager.stop() },
            { $0.isSuspended = true },
            { $0.pushToTalkShortcut = HotkeyShortcut(modifiers: [.option, .command]) },
        ] {
            let manager = HotkeyManager()
            var releases = 0
            manager.onKeyUp = { releases += 1 }
            route(manager, .flagsChanged, 56, [.maskSecondaryFn, .maskShift], 0)
            interruption(manager)
            route(manager, .flagsChanged, 56, [], 0.1)
            await flushCallbacks()
            XCTAssertEqual(releases, 1)
        }
    }

    func testEscapeWorksAgainAfterItsKeyUpWasMissed() async {
        let manager = HotkeyManager(isShortcutHeld: { _ in false })
        manager.escapeCancelsHandsFree = true
        var cancellations = 0
        manager.onHandsFreeCancel = { cancellations += 1 }
        route(manager, .keyDown, 53, [], 0)
        route(manager, .keyDown, 53, [], 0.1, isRepeat: true)
        route(manager, .tapDisabledByTimeout, 0, [], 0.2)
        route(manager, .keyDown, 53, [], 0.3)
        await flushCallbacks()
        XCTAssertEqual(cancellations, 2, "One per press; the repeat in between does not count")
    }

    func testKeyedPushToTalkEndsWithEitherItsKeyOrItsModifier() async {
        for modifierFirst in [true, false] {
            let manager = HotkeyManager()
            manager.pushToTalkShortcut = HotkeyShortcut(modifiers: [.option], keyCode: 49, keyLabel: "Space")
            var events: [String] = []
            manager.onKeyDown = { events.append("down") }
            manager.onKeyUp = { events.append("up") }
            XCTAssertFalse(route(manager, .keyDown, 49, .maskAlternate, 0))
            XCTAssertFalse(route(manager, .keyDown, 49, .maskAlternate, 0.1, isRepeat: true))
            if modifierFirst {
                route(manager, .flagsChanged, 58, [], 0.2)
                XCTAssertFalse(route(manager, .keyDown, 49, [], 0.25, isRepeat: true), "It would type spaces")
            }
            XCTAssertFalse(route(manager, .keyUp, 49, [], 0.3))
            await flushCallbacks()
            XCTAssertEqual(events, ["down", "up"])
            XCTAssertTrue(route(manager, .keyDown, 49, [], 1), "A plain space is not ours")
        }
    }

    func testHeldEnterNeverReachesTheAppAfterItFinishedTheRecording() async {
        let manager = HotkeyManager()
        manager.enterFinishesHandsFree = true
        manager.onHandsFreeFinish = { manager.enterFinishesHandsFree = false }
        XCTAssertFalse(route(manager, .keyDown, 36, [], 0))
        await flushCallbacks()
        XCTAssertFalse(route(manager, .keyDown, 36, [], 0.5, isRepeat: true))
        XCTAssertFalse(route(manager, .keyUp, 36, [], 0.6))
        XCTAssertTrue(route(manager, .keyDown, 36, [], 1))
    }

    func testKeyJoiningTheDefaultShortcutsReportsAnAccidentalStart() async {
        let rightArrow: Int64 = 124
        let cases: [(modifier: Int64, flags: CGEventFlags, delay: TimeInterval, expected: [ShortcutKind])] = [
            (59, [.maskSecondaryFn, .maskControl], 0.2, [.handsFree]),
            (59, [.maskSecondaryFn, .maskControl], 3, [.handsFree]),
            (56, [.maskSecondaryFn, .maskShift], 0.2, [.pushToTalk]),
            (56, [.maskSecondaryFn, .maskShift], 3, []),
        ]
        for (modifier, flags, delay, expected) in cases {
            let manager = HotkeyManager()
            var accidents: [ShortcutKind] = []
            manager.onAccidentalStart = { accidents.append($0) }
            route(manager, .flagsChanged, modifier, flags, 1)
            XCTAssertTrue(route(manager, .keyDown, rightArrow, flags, 1 + delay), "The other shortcut still works")
            route(manager, .flagsChanged, modifier, [], 5)
            route(manager, .keyDown, rightArrow, [], 6)
            await flushCallbacks()
            XCTAssertEqual(accidents, expected)
        }
    }

    @discardableResult
    private func route(
        _ manager: HotkeyManager, _ type: CGEventType, _ key: Int64, _ flags: CGEventFlags, _ time: TimeInterval,
        isRepeat: Bool = false
    ) -> Bool {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: type != .keyUp)!
        event.flags = flags
        event.timestamp = UInt64(time * 1_000_000_000)
        event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        return !manager.handle(type: type, event: event)
    }

    private func flushCallbacks() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}

@MainActor
private final class Keyboard {
    var isShortcutHeld = true
}
