import CoreGraphics
import XCTest
@testable import OpenAIVoiceInput

final class RecordingModeToggleTests: XCTestCase {
    func testStandaloneLeftAndRightControlTapsRepeat() {
        var gesture = ControlTapGesture()
        for (index, key) in [Int64(59), 59, 62, 62].enumerated() {
            let time = Double(index)
            XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: key, flags: .maskControl, time: time, enabled: true))
            XCTAssertTrue(gesture.handle(type: .flagsChanged, keyCode: key, flags: [], time: time + 0.15, enabled: true))
        }
    }

    func testOtherModifiersKeysAndMouseGesturesCancelTap() {
        let interruptions: [(CGEventType, Int64, CGEventFlags)] = [
            (.keyDown, 8, .maskControl), (.keyUp, 8, .maskControl),
            (.flagsChanged, 56, [.maskControl, .maskShift]),
            (.flagsChanged, 63, [.maskControl, .maskSecondaryFn]),
            (.flagsChanged, 62, .maskControl)
        ] + ControlTapGesture.mouseEventTypes.map { ($0, Int64(0), CGEventFlags.maskControl) }
        for (type, key, flags) in interruptions {
            var gesture = ControlTapGesture()
            XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: 59, flags: .maskControl, time: 0, enabled: true))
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
            XCTAssertFalse(gesture.handle(type: .flagsChanged, keyCode: 59, flags: .maskControl, time: 1, enabled: true))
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

    @MainActor
    func testDefaultStartChordReleaseDoesNotToggleInEitherOrder() async {
        for releaseFnFirst in [true, false] {
            let manager = HotkeyManager()
            var starts = 0
            var modeToggles = 0
            manager.onHandsFreeToggle = { starts += 1; manager.controlTapSwitchesInputMode = true }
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

    @MainActor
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

    @MainActor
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

    @MainActor
    func testKeyFirstAndMouseFirstControlChordsDoNotSwitchAndRecover() async {
        let heldInputs: [(CGEventType, CGEventType, Int64)] = [
            (.keyDown, .keyUp, 8),
            (.leftMouseDown, .leftMouseUp, 0),
            (.rightMouseDown, .rightMouseUp, 0),
            (.otherMouseDown, .otherMouseUp, 0)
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

    @MainActor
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

    @MainActor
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

    @MainActor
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

    @MainActor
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

    @MainActor
    func testCustomHandsFreeShortcutAndRepeatedModeTaps() async {
        let manager = HotkeyManager()
        manager.handsFreeShortcut = HotkeyShortcut(modifiers: [.control], keyCode: 2, keyLabel: "D")
        var starts = 0
        var toggles = 0
        manager.onHandsFreeToggle = { starts += 1; manager.controlTapSwitchesInputMode = true }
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

    @MainActor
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

    @discardableResult
    private func route(_ manager: HotkeyManager, _ type: CGEventType, _ key: Int64, _ flags: CGEventFlags, _ time: TimeInterval) -> Bool {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: type != .keyUp)!
        event.flags = flags
        event.timestamp = UInt64(time * 1_000_000_000)
        return manager.handle(type: type, event: event) != nil
    }

    private func flushCallbacks() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}
