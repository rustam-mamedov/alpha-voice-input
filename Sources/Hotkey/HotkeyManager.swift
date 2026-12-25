import CoreGraphics
import Foundation

/// Watches the keyboard through a session event tap and turns it into voice-input actions.
///
/// Every action runs after the tap callback has returned: macOS disables a tap whose callback is slow.
@MainActor
final class HotkeyManager {
    var onKeyDown: (() -> Void)?
    var onKeyUp: (() -> Void)?
    var onHandsFreeToggle: (() -> Void)?
    var onHandsFreeFinish: (() -> Void)?
    var onHandsFreeCancel: (() -> Void)?
    /// A modifier-only shortcut turned out to be the first part of another one, such as Fn-Control-Arrow.
    var onAccidentalStart: ((ShortcutKind) -> Void)?
    var onInputModeToggle: (() -> Void)?
    var onAvailabilityChanged: ((Bool) -> Void)?

    var escapeCancelsHandsFree = false
    var enterFinishesHandsFree = false
    var controlTapSwitchesInputMode = false {
        didSet {
            guard oldValue != controlTapSwitchesInputMode else { return }
            invalidateControlTap()
        }
    }
    var isSuspended = false {
        didSet {
            guard isSuspended else { return }
            invalidateControlTap()
            releasePushToTalk()
            handsFreePressed = false
        }
    }
    var pushToTalkShortcut: HotkeyShortcut = .defaultPushToTalk {
        didSet {
            guard oldValue != pushToTalkShortcut else { return }
            releasePushToTalk()
            invalidateControlTap()
        }
    }
    var handsFreeShortcut: HotkeyShortcut = .defaultHandsFree {
        didSet {
            guard oldValue != handsFreeShortcut else { return }
            handsFreePressed = false
            invalidateControlTap()
        }
    }

    private static let accidentalPushToTalkLimit: TimeInterval = 1

    private let isShortcutHeld: @MainActor (HotkeyShortcut) -> Bool
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    /// The tap holds its own reference, so a callback can never reach a released manager.
    private var tapReference: Unmanaged<HotkeyManager>?
    private var pushToTalkPressed = false
    private var pushToTalkPressedAt: TimeInterval = 0
    private var handsFreePressed = false
    /// Keys whose press was ours. Their repeats and their release must not reach other apps either.
    private var swallowedKeys = Set<Int64>()
    private var controlTap = ControlTapGesture()
    private var controlTapGeneration: UInt = 0

    init(isShortcutHeld: @escaping @MainActor (HotkeyShortcut) -> Bool = HotkeyManager.isHeldOnKeyboard) {
        self.isShortcutHeld = isShortcutHeld
    }

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }
        // macOS reports a disabled tap without being asked; those types are not part of the mask.
        let mask = ([.flagsChanged, .keyDown, .keyUp] + ControlTapGesture.mouseEventTypes)
            .reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }

        let reference = Unmanaged.passRetained(self)
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let manager = Unmanaged<HotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()
                    // The tap's run loop source is attached to the main run loop below.
                    let swallow = MainActor.assumeIsolated { manager.handle(type: type, event: event) }
                    return swallow ? nil : Unmanaged.passUnretained(event)
                },
                userInfo: reference.toOpaque()
            )
        else {
            reference.release()
            Log.hotkey.error("Unable to create global event tap; Input Monitoring or Accessibility is missing")
            onAvailabilityChanged?(false)
            return false
        }

        tapReference = reference
        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        onAvailabilityChanged?(true)
        Log.hotkey.info("Global shortcuts started")
        return true
    }

    func stop() {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
        runLoopSource = nil
        eventTap = nil
        releasePushToTalk()
        handsFreePressed = false
        swallowedKeys = []
        forgetControlTap()
        tapReference?.release()
        tapReference = nil
    }

    /// Returns true when the event is ours and must not reach other apps.
    ///
    /// Tests call this with events that are never posted, so they need no event tap.
    func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            recoverDisabledTap()
            return false
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        recognizeControlTap(type: type, keyCode: keyCode, event: event)
        guard !isSuspended else { return false }

        let time = Double(event.timestamp) / 1_000_000_000
        switch type {
        case .flagsChanged:
            handleModifierOnlyShortcuts(flags: event.flags, time: time)
            releaseKeyedShortcutsIfModifiersChanged(flags: event.flags)
            return false
        case .keyDown:
            // The first press decides whose key it is, and that holds until the key is released.
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return swallowedKeys.contains(keyCode) }
            let isOurs = handleKeyDown(keyCode, flags: event.flags, time: time)
            if isOurs { swallowedKeys.insert(keyCode) } else { swallowedKeys.remove(keyCode) }
            return isOurs
        case .keyUp:
            return handleKeyUp(keyCode)
        default:
            return false
        }
    }

    private func handleKeyDown(_ keyCode: Int64, flags: CGEventFlags, time: TimeInterval) -> Bool {
        if keyCode == KeyCode.escape, escapeCancelsHandsFree {
            runLater { $0.onHandsFreeCancel?() }
            return true
        }
        if KeyCode.enterKeys.contains(keyCode), enterFinishesHandsFree {
            runLater { $0.onHandsFreeFinish?() }
            return true
        }
        if pushToTalkShortcut.matches(flags: flags, keyCode: keyCode) {
            pressPushToTalk(at: time)
            return true
        }
        if handsFreeShortcut.matches(flags: flags, keyCode: keyCode) {
            pressHandsFree()
            return true
        }
        reportAccidentalStart(at: time)
        return false
    }

    private func handleKeyUp(_ keyCode: Int64) -> Bool {
        if pushToTalkShortcut.keyCode == keyCode { releasePushToTalk() }
        if handsFreeShortcut.keyCode == keyCode { handsFreePressed = false }
        return swallowedKeys.remove(keyCode) != nil
    }

    /// Another key has joined the held modifiers, so the user meant a different shortcut.
    private func reportAccidentalStart(at time: TimeInterval) {
        // Later than this the user is dictating, and a stray key must not throw the recording away.
        if pushToTalkShortcut.isModifierOnly, pushToTalkPressed,
            time - pushToTalkPressedAt < Self.accidentalPushToTalkLimit
        {
            runLater { $0.onAccidentalStart?(.pushToTalk) }
        }
        // Hands-free modifiers are normally tapped, so a key pressed while they are down is never dictation.
        if handsFreeShortcut.isModifierOnly, handsFreePressed {
            runLater { $0.onAccidentalStart?(.handsFree) }
        }
    }

    private func handleModifierOnlyShortcuts(flags: CGEventFlags, time: TimeInterval) {
        if pushToTalkShortcut.isModifierOnly {
            if pushToTalkShortcut.matches(flags: flags) { pressPushToTalk(at: time) } else { releasePushToTalk() }
        }
        if handsFreeShortcut.isModifierOnly {
            if handsFreeShortcut.matches(flags: flags) { pressHandsFree() } else { handsFreePressed = false }
        }
    }

    private func releaseKeyedShortcutsIfModifiersChanged(flags: CGEventFlags) {
        let currentModifiers = ShortcutModifiers(eventFlags: flags)
        if !pushToTalkShortcut.isModifierOnly, currentModifiers != pushToTalkShortcut.modifiers {
            releasePushToTalk()
        }
        if !handsFreeShortcut.isModifierOnly, currentModifiers != handsFreeShortcut.modifiers {
            handsFreePressed = false
        }
    }

    private func pressPushToTalk(at time: TimeInterval) {
        guard !pushToTalkPressed else { return }
        pushToTalkPressed = true
        pushToTalkPressedAt = time
        runLater { $0.onKeyDown?() }
    }

    private func releasePushToTalk() {
        guard pushToTalkPressed else { return }
        pushToTalkPressed = false
        runLater { $0.onKeyUp?() }
    }

    private func pressHandsFree() {
        guard !handsFreePressed else { return }
        handsFreePressed = true
        runLater { $0.onHandsFreeToggle?() }
    }

    private func recognizeControlTap(type: CGEventType, keyCode: Int64, event: CGEvent) {
        let tapped = controlTap.handle(
            type: type, keyCode: keyCode, flags: event.flags,
            time: Double(event.timestamp) / 1_000_000_000,
            enabled: controlTapSwitchesInputMode && !isSuspended,
            mouseButton: event.getIntegerValueField(.mouseEventButtonNumber)
        )
        guard tapped else { return }
        let generation = controlTapGeneration
        runLater { manager in
            // The recording this tap belonged to may have ended in the meantime.
            guard manager.controlTapSwitchesInputMode, !manager.isSuspended,
                manager.controlTapGeneration == generation
            else { return }
            manager.onInputModeToggle?()
        }
    }

    /// Events are lost while a tap is disabled. A missed key-up would leave the microphone on.
    private func recoverDisabledTap() {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
        forgetControlTap()
        if !isShortcutHeld(pushToTalkShortcut) { releasePushToTalk() }
        if !isShortcutHeld(handsFreeShortcut) { handsFreePressed = false }
        Log.hotkey.warning("Event tap was disabled and has been re-enabled")
    }

    private func forgetControlTap() {
        invalidateControlTap()
        controlTap = ControlTapGesture()
    }

    private func invalidateControlTap() {
        controlTap.invalidate()
        controlTapGeneration &+= 1
    }

    private func runLater(_ action: @escaping @MainActor (HotkeyManager) -> Void) {
        DispatchQueue.main.async { [weak self] in
            if let self { action(self) }
        }
    }

    /// Reads the physical keyboard instead of relying on events seen so far.
    static func isHeldOnKeyboard(_ shortcut: HotkeyShortcut) -> Bool {
        let state = CGEventSourceStateID.combinedSessionState
        guard ShortcutModifiers(eventFlags: CGEventSource.flagsState(state)) == shortcut.modifiers else {
            return false
        }
        return shortcut.keyCode.map { CGEventSource.keyState(state, key: CGKeyCode($0)) } ?? true
    }
}
