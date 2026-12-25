import CoreGraphics
import XCTest

@testable import AlphaVoiceInput

final class HotkeyShortcutTests: XCTestCase {
    func testPushToTalkRequiresFnAndShiftTogether() {
        XCTAssertFalse(HotkeyShortcut.defaultPushToTalk.matches(flags: []))
        XCTAssertFalse(HotkeyShortcut.defaultPushToTalk.matches(flags: .maskSecondaryFn))
        XCTAssertFalse(HotkeyShortcut.defaultPushToTalk.matches(flags: .maskShift))
        XCTAssertTrue(HotkeyShortcut.defaultPushToTalk.matches(flags: [.maskSecondaryFn, .maskShift]))
        XCTAssertFalse(HotkeyShortcut.defaultPushToTalk.matches(flags: [.maskSecondaryFn, .maskShift, .maskControl]))
    }

    func testHandsFreeToggleRequiresFnAndControlTogether() {
        XCTAssertFalse(HotkeyShortcut.defaultHandsFree.matches(flags: []))
        XCTAssertFalse(HotkeyShortcut.defaultHandsFree.matches(flags: .maskSecondaryFn))
        XCTAssertFalse(HotkeyShortcut.defaultHandsFree.matches(flags: .maskControl))
        XCTAssertTrue(HotkeyShortcut.defaultHandsFree.matches(flags: [.maskSecondaryFn, .maskControl]))
        XCTAssertFalse(HotkeyShortcut.defaultHandsFree.matches(flags: [.maskSecondaryFn, .maskControl, .maskShift]))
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
}
