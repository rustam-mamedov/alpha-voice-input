import CoreGraphics
import Foundation

final class HotkeyManager {
    var onKeyDown: (() -> Void)?
    var onKeyUp: (() -> Void)?
    var onHandsFreeToggle: (() -> Void)?
    var onHandsFreeFinish: (() -> Void)?
    var onHandsFreeCancel: (() -> Void)?
    var onAvailabilityChanged: ((Bool) -> Void)?
    var escapeCancelsHandsFree = false
    var enterFinishesHandsFree = false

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
        Log.hotkey.info("Global shortcuts and hands-free Enter/Escape controls started")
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

        if (type == .keyDown || type == .keyUp),
           Self.isEscapeKeyCode(event.getIntegerValueField(.keyboardEventKeycode)) {
            if type == .keyDown && escapeCancelsHandsFree {
                if !cancellingEscapePressed {
                    cancellingEscapePressed = true
                    DispatchQueue.main.async { [weak self] in self?.onHandsFreeCancel?() }
                }
                // Do not forward the cancelling Escape to the app receiving dictation.
                return nil
            }
            if type == .keyUp && cancellingEscapePressed {
                cancellingEscapePressed = false
                return nil
            }
        }

        if (type == .keyDown || type == .keyUp),
           Self.isEnterKeyCode(event.getIntegerValueField(.keyboardEventKeycode)) {
            if type == .keyDown && enterFinishesHandsFree {
                if !finishingEnterPressed {
                    finishingEnterPressed = true
                    DispatchQueue.main.async { [weak self] in self?.onHandsFreeFinish?() }
                }
                // Finish recording without submitting anything already in the target app.
                return nil
            }
            if type == .keyUp && finishingEnterPressed {
                finishingEnterPressed = false
                return nil
            }
        }

        guard type == .flagsChanged else {
            return Unmanaged.passUnretained(event)
        }

        let pushToTalkIsHeld = Self.isPushToTalkActive(flags: event.flags)
        if pushToTalkIsHeld && !pushToTalkPressed {
            pushToTalkPressed = true
            DispatchQueue.main.async { [weak self] in self?.onKeyDown?() }
        } else if !pushToTalkIsHeld && pushToTalkPressed {
            pushToTalkPressed = false
            DispatchQueue.main.async { [weak self] in self?.onKeyUp?() }
        }

        let handsFreeIsHeld = Self.isHandsFreeToggleActive(flags: event.flags)
        if handsFreeIsHeld && !handsFreePressed {
            handsFreePressed = true
            DispatchQueue.main.async { [weak self] in self?.onHandsFreeToggle?() }
        } else if !handsFreeIsHeld {
            handsFreePressed = false
        }

        // Modifier events must keep flowing so Shift never appears stuck in the focused app.
        return Unmanaged.passUnretained(event)
    }

    static func isPushToTalkActive(flags: CGEventFlags) -> Bool {
        flags.contains(.maskSecondaryFn) && flags.contains(.maskShift)
            && !flags.contains(.maskControl)
    }

    static func isHandsFreeToggleActive(flags: CGEventFlags) -> Bool {
        flags.contains(.maskSecondaryFn) && flags.contains(.maskControl)
            && !flags.contains(.maskShift)
    }

    static func isEscapeKeyCode(_ keyCode: Int64) -> Bool { keyCode == 53 }

    static func isEnterKeyCode(_ keyCode: Int64) -> Bool {
        keyCode == 36 || keyCode == 76 // Return and numeric-keypad Enter
    }
}
