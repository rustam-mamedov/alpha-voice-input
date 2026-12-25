import CoreGraphics
import Foundation

/// Virtual key codes of the keys that finish or cancel a hands-free recording.
enum KeyCode {
    static let escape: Int64 = 53
    /// Return and the keypad's Enter.
    static let enterKeys: Set<Int64> = [36, 76]
}

struct ShortcutModifiers: OptionSet, Codable, Hashable {
    let rawValue: UInt

    static let function = Self(rawValue: 1 << 0)
    static let control = Self(rawValue: 1 << 1)
    static let option = Self(rawValue: 1 << 2)
    static let shift = Self(rawValue: 1 << 3)
    static let command = Self(rawValue: 1 << 4)
    static let supported: Self = [.function, .control, .option, .shift, .command]

    init(rawValue: UInt) { self.rawValue = rawValue }

    init(eventFlags: CGEventFlags) {
        var value: Self = []
        if eventFlags.contains(.maskSecondaryFn) { value.insert(.function) }
        if eventFlags.contains(.maskControl) { value.insert(.control) }
        if eventFlags.contains(.maskAlternate) { value.insert(.option) }
        if eventFlags.contains(.maskShift) { value.insert(.shift) }
        if eventFlags.contains(.maskCommand) { value.insert(.command) }
        self = value
    }

    var count: Int { rawValue.nonzeroBitCount }

    var displayParts: [String] {
        var parts: [String] = []
        if contains(.function) { parts.append("fn") }
        if contains(.control) { parts.append("⌃") }
        if contains(.option) { parts.append("⌥") }
        if contains(.shift) { parts.append("⇧") }
        if contains(.command) { parts.append("⌘") }
        return parts
    }
}

struct HotkeyShortcut: Codable, Equatable, Hashable {
    let modifiers: ShortcutModifiers
    let keyCode: Int64?
    let keyLabel: String?

    static let defaultPushToTalk = Self(modifiers: [.function, .shift])
    static let defaultHandsFree = Self(modifiers: [.function, .control])

    init(modifiers: ShortcutModifiers, keyCode: Int64? = nil, keyLabel: String? = nil) {
        self.modifiers = modifiers.intersection(.supported)
        self.keyCode = keyCode
        self.keyLabel = keyLabel
    }

    var displayString: String {
        (modifiers.displayParts + (keyLabel.map { [$0] } ?? [])).joined(separator: "  ")
    }

    var compactDisplayString: String {
        (modifiers.displayParts + (keyLabel.map { [$0] } ?? [])).joined(separator: " ")
    }

    var isModifierOnly: Bool { keyCode == nil }

    var validationMessage: String? {
        if let keyCode, keyCode == KeyCode.escape || KeyCode.enterKeys.contains(keyCode) {
            return "Enter and Escape are reserved for hands-free controls."
        }
        if isModifierOnly && modifiers.count < 2 {
            return "Press at least two modifier keys together."
        }
        if !isModifierOnly && modifiers.isEmpty && !Self.functionKeyCodes.contains(keyCode ?? -1) {
            return "Add a modifier such as Command, Option, Control, Shift, or Fn."
        }
        return nil
    }

    func matches(flags: CGEventFlags, keyCode eventKeyCode: Int64? = nil) -> Bool {
        ShortcutModifiers(eventFlags: flags) == modifiers && keyCode == eventKeyCode
    }

    private static let functionKeyCodes: Set<Int64> = [
        64, 79, 80, 90, 96, 97, 98, 99, 100, 101,
        103, 105, 106, 107, 109, 111, 113, 118, 120, 122,
    ]
}
