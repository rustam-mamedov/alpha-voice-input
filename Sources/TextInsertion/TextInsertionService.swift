import AppKit
import ApplicationServices
import Foundation

enum TextInsertionError: LocalizedError {
    case accessibilityDenied
    case targetUnavailable
    case pasteFailed

    var errorDescription: String? {
        switch self {
        case .accessibilityDenied: return "Accessibility permission is required to insert text"
        case .targetUnavailable: return "The original app is no longer running"
        case .pasteFailed: return "Could not insert text into the focused field"
        }
    }
}

private struct ClipboardSnapshot {
    let items: [[NSPasteboard.PasteboardType: Data]]

    init(pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in
                item.data(forType: type).map { (type, $0) }
            })
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let restoredItems = items.map { stored -> NSPasteboardItem in
            let item = NSPasteboardItem()
            stored.forEach { item.setData($0.value, forType: $0.key) }
            return item
        }
        if !restoredItems.isEmpty { pasteboard.writeObjects(restoredItems) }
    }
}

@MainActor
final class TextInsertionService {
    /// `onDelivered` runs as soon as the text reaches the target, before the clipboard is restored.
    func insert(
        _ text: String,
        into target: NSRunningApplication,
        onDelivered: () -> Void
    ) async throws {
        try Task.checkCancellation()
        guard AXIsProcessTrusted() else { throw TextInsertionError.accessibilityDenied }
        guard !target.isTerminated else { throw TextInsertionError.targetUnavailable }

        let bundleIdentifier = target.bundleIdentifier ?? "unknown"
        Log.insertion.info("Preparing insertion into \(bundleIdentifier, privacy: .public), pid=\(target.processIdentifier, privacy: .public)")
        try await activateAndWait(for: target)
        try Task.checkCancellation()

        if !Self.prefersClipboardPaste(bundleIdentifier: target.bundleIdentifier),
           insertUsingAccessibility(text) {
            Log.insertion.info("Inserted text using Accessibility selected-text attribute")
            onDelivered()
            return
        }

        try await pasteWithClipboardPreservation(text, target: target, onDelivered: onDelivered)
        Log.insertion.info("Inserted text using preserved-clipboard paste into \(bundleIdentifier, privacy: .public)")
    }

    nonisolated static func prefersClipboardPaste(bundleIdentifier: String?) -> Bool {
        requiresDirectPIDPaste(bundleIdentifier: bundleIdentifier)
            || isBrowser(bundleIdentifier: bundleIdentifier)
    }

    nonisolated static func requiresDirectPIDPaste(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier = bundleIdentifier?.lowercased() else { return false }
        // JetBrains exposes its integrated terminal as editable Accessibility text,
        // but changing AXSelectedText only updates the rendered view. Terminal TUIs
        // such as Claude Code never receive that text in their internal input state.
        if bundleIdentifier.hasPrefix("com.jetbrains.") { return true }

        let terminalBundleIdentifiers = [
            "com.apple.terminal",
            "com.googlecode.iterm2",
            "dev.warp.warp-stable",
            "dev.warp.warp",
            "com.mitchellh.ghostty",
            "net.kovidgoyal.kitty",
            "org.alacritty",
            "com.github.wez.wezterm",
            "co.zeit.hyper",
            "com.eugeny.tabby",
            "com.cmuxterm.app",
            "com.google.android.studio"
        ]
        return terminalBundleIdentifiers.contains(bundleIdentifier)
    }

    nonisolated static func isBrowser(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier = bundleIdentifier?.lowercased() else { return false }
        // Browser contenteditable controls can report a successful AXSelectedText
        // write without dispatching the DOM input event expected by editors such
        // as ChatGPT. A real foreground Cmd+V keeps the browser and its JS editor
        // state in sync.
        let browserBundleIdentifierPrefixes = [
            "com.google.chrome",
            "com.apple.safari",
            "com.microsoft.edgemac",
            "com.brave.browser",
            "company.thebrowser.browser",
            "company.thebrowser.dia",
            "org.mozilla.firefox",
            "com.vivaldi.vivaldi",
            "com.operasoftware.opera",
            "com.kagi.kagimacos"
        ]
        return browserBundleIdentifierPrefixes.contains {
            bundleIdentifier == $0 || bundleIdentifier.hasPrefix("\($0).")
        }
    }

    private func activateAndWait(for target: NSRunningApplication) async throws {
        try Task.checkCancellation()
        let applicationElement = AXUIElementCreateApplication(target.processIdentifier)
        _ = AXUIElementSetAttributeValue(
            applicationElement,
            kAXFrontmostAttribute as CFString,
            kCFBooleanTrue
        )
        _ = target.activate(options: [.activateAllWindows])

        for _ in 0..<20 {
            let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if target.isActive || frontmostPID == target.processIdentifier {
                try await Task.sleep(for: .milliseconds(80))
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        Log.insertion.warning("Target application did not report active before insertion; using direct PID event routing")
    }

    private func insertUsingAccessibility(_ text: String) -> Bool {
        let system = AXUIElementCreateSystemWide()
        var focusedApplication: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            system,
            kAXFocusedApplicationAttribute as CFString,
            &focusedApplication
        ) == .success, let application = focusedApplication else { return false }

        var focusedElement: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application as! AXUIElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedElement
        ) == .success, let element = focusedElement else { return false }

        return AXUIElementSetAttributeValue(
            element as! AXUIElement,
            kAXSelectedTextAttribute as CFString,
            text as CFTypeRef
        ) == .success
    }

    private func pasteWithClipboardPreservation(
        _ text: String,
        target: NSRunningApplication,
        onDelivered: () -> Void
    ) async throws {
        let restoreDelay: Duration = Self.prefersClipboardPaste(bundleIdentifier: target.bundleIdentifier)
            ? .milliseconds(700)
            : .milliseconds(350)
        try await Self.withPreservedClipboard(
            text,
            pasteboard: .general,
            restoreDelay: restoreDelay,
            onDelivered: onDelivered
        ) {
            guard let source = CGEventSource(stateID: .combinedSessionState),
                  let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else {
                throw TextInsertionError.pasteFailed
            }
            keyDown.flags = .maskCommand
            keyUp.flags = .maskCommand
            if Self.requiresDirectPIDPaste(bundleIdentifier: target.bundleIdentifier) {
                keyDown.postToPid(target.processIdentifier)
                keyUp.postToPid(target.processIdentifier)
            } else {
                keyDown.post(tap: .cghidEventTap)
                keyUp.post(tap: .cghidEventTap)
            }
        }
    }

    /// Pastes `text`, reports delivery, then waits `restoreDelay` so the target can read the
    /// clipboard before the user's previous contents come back.
    static func withPreservedClipboard(
        _ text: String,
        pasteboard: NSPasteboard,
        restoreDelay: Duration,
        onDelivered: () -> Void,
        performPaste: () async throws -> Void
    ) async throws {
        try Task.checkCancellation()
        let snapshot = ClipboardSnapshot(pasteboard: pasteboard)
        pasteboard.clearContents()
        var ownedChangeCount = pasteboard.changeCount
        defer {
            // Never overwrite a clipboard change made by the user.
            if pasteboard.changeCount == ownedChangeCount { snapshot.restore(to: pasteboard) }
        }
        guard pasteboard.setString(text, forType: .string) else { throw TextInsertionError.pasteFailed }
        ownedChangeCount = pasteboard.changeCount
        try Task.checkCancellation()
        try await performPaste()
        onDelivered()
        try await Task.sleep(for: restoreDelay)
    }
}
