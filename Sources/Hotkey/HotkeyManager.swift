import CoreGraphics
import Foundation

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
        if let keyCode, Self.reservedKeyCodes.contains(keyCode) {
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

    private static let reservedKeyCodes: Set<Int64> = [36, 53, 76]
    private static let functionKeyCodes: Set<Int64> = [
        64, 79, 80, 90, 96, 97, 98, 99, 100, 101,
        103, 105, 106, 107, 109, 111, 113, 118, 120, 122
    ]
}

final class HotkeyManager {
    var onKeyDown: (() -> Void)?
    var onKeyUp: (() -> Void)?
    var onHandsFreeToggle: (() -> Void)?
    var onHandsFreeFinish: (() -> Void)?
    var onHandsFreeCancel: (() -> Void)?
    var onAvailabilityChanged: ((Bool) -> Void)?
    var escapeCancelsHandsFree = false
    var enterFinishesHandsFree = false
    var isSuspended = false {
        didSet {
            guard isSuspended else { return }
            if pushToTalkPressed {
                DispatchQueue.main.async { [weak self] in self?.onKeyUp?() }
            }
            pushToTalkPressed = false
            handsFreePressed = false
        }
    }

    var pushToTalkShortcut: HotkeyShortcut = .defaultPushToTalk {
        didSet { pushToTalkPressed = false }
    }
    var handsFreeShortcut: HotkeyShortcut = .defaultHandsFree {
        didSet { handsFreePressed = false }
    }

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var pushToTalkPressed = false
    private var handsFreePressed = false
    private var cancellingEscapePressed = false
    private var finishingEnterPressed = false

    deinit { stop() }

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }
        let mask = (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
            | (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
            | (CGEventMask(1) << CGEventType.tapDisabledByTimeout.rawValue)
            | (CGEventMask(1) << CGEventType.tapDisabledByUserInput.rawValue)

        let pointer = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()
                return manager.handle(proxy: proxy, type: type, event: event)
            },
            userInfo: pointer
        ) else {
            Log.hotkey.error("Unable to create global event tap; Input Monitoring or Accessibility is missing")
            onAvailabilityChanged?(false)
            return false
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        onAvailabilityChanged?(true)
        Log.hotkey.info("Configurable global shortcuts and hands-free Enter/Escape controls started")
        return true
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
        runLoopSource = nil
        eventTap = nil
        pushToTalkPressed = false
        handsFreePressed = false
        cancellingEscapePressed = false
        finishingEnterPressed = false
    }

    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            Log.hotkey.warning("Event tap was disabled and has been re-enabled")
            return Unmanaged.passUnretained(event)
        }

        guard !isSuspended else {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if (type == .keyDown || type == .keyUp), Self.isEscapeKeyCode(keyCode) {
            if type == .keyDown && escapeCancelsHandsFree {
                if !cancellingEscapePressed {
                    cancellingEscapePressed = true
                    DispatchQueue.main.async { [weak self] in self?.onHandsFreeCancel?() }
                }
                return nil
            }
            if type == .keyUp && cancellingEscapePressed {
                cancellingEscapePressed = false
                return nil
            }
        }

        if (type == .keyDown || type == .keyUp), Self.isEnterKeyCode(keyCode) {
            if type == .keyDown && enterFinishesHandsFree {
                if !finishingEnterPressed {
                    finishingEnterPressed = true
                    DispatchQueue.main.async { [weak self] in self?.onHandsFreeFinish?() }
                }
                return nil
            }
            if type == .keyUp && finishingEnterPressed {
                finishingEnterPressed = false
                return nil
            }
        }

        if type == .flagsChanged {
            handleModifierOnlyShortcuts(flags: event.flags)
            releaseKeyedShortcutsIfModifiersChanged(flags: event.flags)
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown || type == .keyUp else {
            return Unmanaged.passUnretained(event)
        }

        var shouldConsume = false
        if pushToTalkShortcut.keyCode == keyCode {
            if type == .keyDown && pushToTalkShortcut.matches(flags: event.flags, keyCode: keyCode) {
                shouldConsume = true
                if !pushToTalkPressed {
                    pushToTalkPressed = true
                    DispatchQueue.main.async { [weak self] in self?.onKeyDown?() }
                }
            } else if type == .keyUp && pushToTalkPressed {
                shouldConsume = true
                pushToTalkPressed = false
                DispatchQueue.main.async { [weak self] in self?.onKeyUp?() }
            }
        }

        if handsFreeShortcut.keyCode == keyCode {
            if type == .keyDown && handsFreeShortcut.matches(flags: event.flags, keyCode: keyCode) {
                shouldConsume = true
                if !handsFreePressed {
                    handsFreePressed = true
                    DispatchQueue.main.async { [weak self] in self?.onHandsFreeToggle?() }
                }
            } else if type == .keyUp && handsFreePressed {
                shouldConsume = true
                handsFreePressed = false
            }
        }

        return shouldConsume ? nil : Unmanaged.passUnretained(event)
    }

    private func handleModifierOnlyShortcuts(flags: CGEventFlags) {
        if pushToTalkShortcut.isModifierOnly {
            let active = pushToTalkShortcut.matches(flags: flags)
            if active && !pushToTalkPressed {
                pushToTalkPressed = true
                DispatchQueue.main.async { [weak self] in self?.onKeyDown?() }
            } else if !active && pushToTalkPressed {
                pushToTalkPressed = false
                DispatchQueue.main.async { [weak self] in self?.onKeyUp?() }
            }
        }

        if handsFreeShortcut.isModifierOnly {
            let active = handsFreeShortcut.matches(flags: flags)
            if active && !handsFreePressed {
                handsFreePressed = true
                DispatchQueue.main.async { [weak self] in self?.onHandsFreeToggle?() }
            } else if !active {
                handsFreePressed = false
            }
        }
    }

    private func releaseKeyedShortcutsIfModifiersChanged(flags: CGEventFlags) {
        let currentModifiers = ShortcutModifiers(eventFlags: flags)
        if !pushToTalkShortcut.isModifierOnly,
           pushToTalkPressed,
           currentModifiers != pushToTalkShortcut.modifiers {
            pushToTalkPressed = false
            DispatchQueue.main.async { [weak self] in self?.onKeyUp?() }
        }
        if !handsFreeShortcut.isModifierOnly,
           handsFreePressed,
           currentModifiers != handsFreeShortcut.modifiers {
            handsFreePressed = false
        }
    }

    static func isPushToTalkActive(flags: CGEventFlags) -> Bool {
        HotkeyShortcut.defaultPushToTalk.matches(flags: flags)
    }

    static func isHandsFreeToggleActive(flags: CGEventFlags) -> Bool {
        HotkeyShortcut.defaultHandsFree.matches(flags: flags)
    }

    static func isEscapeKeyCode(_ keyCode: Int64) -> Bool { keyCode == 53 }

    static func isEnterKeyCode(_ keyCode: Int64) -> Bool {
        keyCode == 36 || keyCode == 76
    }
}
