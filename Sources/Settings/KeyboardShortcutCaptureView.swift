import AppKit
import SwiftUI

enum ShortcutKind: Equatable {
    case pushToTalk
    case handsFree
}

/// An invisible view that records the next key combination while `activeKind` is set.
struct KeyboardShortcutCaptureView: NSViewRepresentable {
    let activeKind: ShortcutKind?
    let otherShortcut: HotkeyShortcut
    let onPreview: (HotkeyShortcut?) -> Void
    let onCommit: (HotkeyShortcut) -> Void
    let onCancel: () -> Void
    let onError: (String) -> Void

    func makeNSView(context: Context) -> ShortcutCaptureNSView {
        let view = ShortcutCaptureNSView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: ShortcutCaptureNSView, context: Context) {
        update(nsView)
        guard nsView.activeKind != activeKind else { return }
        nsView.activeKind = activeKind
        nsView.candidateModifiers = []
        if activeKind != nil {
            DispatchQueue.main.async { [weak nsView] in
                nsView?.window?.makeFirstResponder(nsView)
            }
        } else if nsView.window?.firstResponder === nsView {
            nsView.window?.makeFirstResponder(nil)
        }
    }

    private func update(_ view: ShortcutCaptureNSView) {
        view.otherShortcut = otherShortcut
        view.onPreview = onPreview
        view.onCommit = onCommit
        view.onCancel = onCancel
        view.onError = onError
    }
}

final class ShortcutCaptureNSView: NSView {
    var activeKind: ShortcutKind?
    var otherShortcut = HotkeyShortcut.defaultHandsFree
    var candidateModifiers: ShortcutModifiers = []
    var onPreview: ((HotkeyShortcut?) -> Void)?
    var onCommit: ((HotkeyShortcut) -> Void)?
    var onCancel: (() -> Void)?
    var onError: ((String) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidResignKey), name: NSWindow.didResignKeyNotification, object: window
        )
    }

    /// Global shortcuts are off during a capture, so it must not outlive the window's focus.
    @objc private func windowDidResignKey() {
        if activeKind != nil { onCancel?() }
    }

    override func keyDown(with event: NSEvent) {
        guard activeKind != nil else {
            super.keyDown(with: event)
            return
        }
        _ = captureKey(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard activeKind != nil else { return super.performKeyEquivalent(with: event) }
        return captureKey(event)
    }

    override func flagsChanged(with event: NSEvent) {
        guard activeKind != nil else {
            super.flagsChanged(with: event)
            return
        }

        let modifiers = Self.modifiers(from: event.modifierFlags)
        if !modifiers.isEmpty {
            if modifiers.count >= candidateModifiers.count {
                candidateModifiers = modifiers
            }
            onPreview?(HotkeyShortcut(modifiers: candidateModifiers))
        } else if !candidateModifiers.isEmpty {
            let shortcut = HotkeyShortcut(modifiers: candidateModifiers)
            candidateModifiers = []
            validateAndCommit(shortcut)
        }
    }

    private func captureKey(_ event: NSEvent) -> Bool {
        guard !event.isARepeat else { return true }
        let modifiers = Self.modifiers(from: event.modifierFlags)
        let keyCode = Int64(event.keyCode)

        if keyCode == KeyCode.escape && modifiers.isEmpty {
            onCancel?()
            return true
        }

        let shortcut = HotkeyShortcut(
            modifiers: modifiers,
            keyCode: keyCode,
            keyLabel: Self.keyLabel(for: event)
        )
        candidateModifiers = []
        onPreview?(shortcut)
        validateAndCommit(shortcut)
        return true
    }

    private func validateAndCommit(_ shortcut: HotkeyShortcut) {
        if let message = shortcut.validationMessage {
            onPreview?(nil)
            onError?(message)
            return
        }
        if shortcut == otherShortcut {
            onPreview?(nil)
            onError?("That combination is already assigned to the other voice mode.")
            return
        }
        onCommit?(shortcut)
    }

    private static func modifiers(from flags: NSEvent.ModifierFlags) -> ShortcutModifiers {
        var modifiers: ShortcutModifiers = []
        if flags.contains(.function) { modifiers.insert(.function) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }

    private static func keyLabel(for event: NSEvent) -> String {
        let names: [UInt16: String] = [
            36: "↩", 48: "Tab", 49: "Space", 51: "⌫", 53: "Esc", 71: "Clear",
            76: "Enter", 117: "⌦", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
            123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
            105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
            80: "F19", 90: "F20",
        ]
        if let name = names[event.keyCode] { return name }
        let characters =
            event.charactersIgnoringModifiers?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased() ?? ""
        return characters.isEmpty ? "Key \(event.keyCode)" : characters
    }
}
