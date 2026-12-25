import CoreGraphics
import Foundation

/// Recognizes Control pressed and released on its own. Any other key, modifier or mouse button in between
/// makes it part of a normal shortcut, which must keep working while recording.
struct ControlTapGesture {
    static let maximumDuration: TimeInterval = 0.6
    static let controlKeyCodes: Set<Int64> = [59, 62]
    static let mouseEventTypes: [CGEventType] = [
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
        .otherMouseDown, .otherMouseUp, .leftMouseDragged, .rightMouseDragged,
        .otherMouseDragged, .scrollWheel,
    ]

    private var previousModifiers: ShortcutModifiers = []
    private var candidate: (keyCode: Int64, beganAt: TimeInterval)?
    private var heldKeys = Set<Int64>()
    private var heldMouseButtons = Set<Int64>()

    mutating func invalidate() { candidate = nil }

    mutating func handle(
        type: CGEventType, keyCode: Int64, flags: CGEventFlags,
        time: TimeInterval, enabled: Bool, mouseButton: Int64 = 2
    ) -> Bool {
        let modifiers = ShortcutModifiers(eventFlags: flags)
        let previous = previousModifiers
        previousModifiers = modifiers
        // Track held inputs even outside listening so key-first and button-first
        // Control chords cannot be mistaken for a standalone tap.
        switch type {
        case .keyDown: heldKeys.insert(keyCode)
        case .keyUp: heldKeys.remove(keyCode)
        case .leftMouseDown, .leftMouseDragged: heldMouseButtons.insert(0)
        case .leftMouseUp: heldMouseButtons.remove(0)
        case .rightMouseDown, .rightMouseDragged: heldMouseButtons.insert(1)
        case .rightMouseUp: heldMouseButtons.remove(1)
        case .otherMouseDown, .otherMouseDragged: heldMouseButtons.insert(max(2, mouseButton))
        case .otherMouseUp: heldMouseButtons.remove(max(2, mouseButton))
        default: break
        }
        guard enabled else {
            invalidate()
            return false
        }

        if type == .flagsChanged {
            if let candidate {
                invalidate()
                let duration = time - candidate.beganAt
                return modifiers.isEmpty && previous == .control
                    && keyCode == candidate.keyCode
                    && duration >= 0 && duration <= Self.maximumDuration
            }
            if previous.isEmpty && modifiers == .control && Self.controlKeyCodes.contains(keyCode)
                && heldKeys.isEmpty && heldMouseButtons.isEmpty
            {
                candidate = (keyCode, time)
            }
        } else if type == .keyDown || type == .keyUp || Self.mouseEventTypes.contains(type) {
            invalidate()
        }
        return false
    }
}
