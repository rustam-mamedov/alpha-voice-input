import AppKit
import ApplicationServices
import Foundation

enum TextInsertionError: LocalizedError {
    case accessibilityDenied
    case targetUnavailable
    case targetNotFrontmost
    case pasteFailed

    var errorDescription: String? {
        switch self {
        case .accessibilityDenied: return "Accessibility permission is required to insert text"
        case .targetUnavailable: return "The original app is no longer running"
        case .targetNotFrontmost: return "Could not switch back to the original app"
        case .pasteFailed: return "Could not insert text into the focused field"
        }
    }
}

private struct ClipboardSnapshot {
    let items: [[NSPasteboard.PasteboardType: Data]]

    init(pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            Dictionary(
                item.types.compactMap { type in item.data(forType: type).map { (type, $0) } },
                uniquingKeysWith: { first, _ in first }
            )
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let restoredItems = items.map { stored -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in stored { item.setData(data, forType: type) }
            return item
        }
        if !restoredItems.isEmpty { pasteboard.writeObjects(restoredItems) }
    }
}

/// How text reaches the focused field of one app.
enum InsertionStrategy: Equatable {
    /// Write the text through Accessibility; paste only if the field refuses it.
    case accessibility
    /// Press Command-V in the frontmost app.
    case foregroundPaste
    /// Send Command-V straight to the app's process.
    case processPaste

    init(bundleIdentifier: String?) {
        guard let bundleIdentifier = bundleIdentifier?.lowercased() else {
            self = .accessibility
            return
        }
        if Self.terminals.contains(bundleIdentifier) || bundleIdentifier.hasPrefix("com.jetbrains.") {
            self = .processPaste
        } else if Self.browsers.contains(where: { bundleIdentifier == $0 || bundleIdentifier.hasPrefix("\($0).") }) {
            self = .foregroundPaste
        } else {
            self = .accessibility
        }
    }

    /// Only a key press addressed to a process is certain to stay out of other apps.
    var requiresFrontmostTarget: Bool { self != .processPaste }

    /// Terminals and browsers read the clipboard later than native text fields do.
    var clipboardRestoreDelay: Duration { self == .accessibility ? .milliseconds(350) : .milliseconds(700) }

    /// JetBrains exposes its integrated terminal as editable Accessibility text, but changing
    /// AXSelectedText only updates the rendered view. Terminal TUIs such as Claude Code never receive
    /// that text in their internal input state.
    private static let terminals: Set<String> = [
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
        "com.google.android.studio",
    ]

    /// Browser contenteditable controls can report a successful AXSelectedText write without
    /// dispatching the DOM input event expected by editors such as ChatGPT. A real Command-V keeps
    /// the browser and its JavaScript editor state in sync.
    private static let browsers = [
        "com.google.chrome",
        "com.apple.safari",
        "com.microsoft.edgemac",
        "com.brave.browser",
        "company.thebrowser.browser",
        "company.thebrowser.dia",
        "org.chromium.chromium",
        "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition",
        "org.mozilla.nightly",
        "com.vivaldi.vivaldi",
        "com.operasoftware.opera",
        "com.operasoftware.operagx",
        "com.kagi.kagimacos",
    ]
}

@MainActor
protocol TextInserting {
    /// Puts the text at the cursor of `target`. `onDelivered` runs once, as soon as the text is there; the
    /// method returns later, after the clipboard is restored.
    func insert(_ text: String, into target: NSRunningApplication, onDelivered: () -> Void) async throws
    /// Called when the app quits: blocks until a clipboard still in use has been given back.
    func finishClipboardRestore()
}

@MainActor
final class TextInsertionService: TextInserting {
    private static var pendingRestore: (due: Date, restore: () -> Void)?

    func insert(
        _ text: String,
        into target: NSRunningApplication,
        onDelivered: () -> Void
    ) async throws {
        try Task.checkCancellation()
        guard AXIsProcessTrusted() else { throw TextInsertionError.accessibilityDenied }
        guard !target.isTerminated else { throw TextInsertionError.targetUnavailable }

        let bundleIdentifier = target.bundleIdentifier ?? "unknown"
        Log.insertion.info(
            "Preparing insertion into \(bundleIdentifier, privacy: .public), pid=\(target.processIdentifier, privacy: .public)"
        )
        let strategy = InsertionStrategy(bundleIdentifier: target.bundleIdentifier)
        let isFrontmost = try await activateAndWait(for: target)
        // Without this check the text would land in whichever app is in front instead.
        guard isFrontmost || !strategy.requiresFrontmostTarget else {
            throw TextInsertionError.targetNotFrontmost
        }

        if strategy == .accessibility, insertUsingAccessibility(text) {
            Log.insertion.info("Inserted text using Accessibility selected-text attribute")
            onDelivered()
            return
        }

        try await Self.withPreservedClipboard(
            text,
            pasteboard: .general,
            restoreDelay: strategy.clipboardRestoreDelay,
            onDelivered: onDelivered
        ) {
            try Self.pressCommandV(in: strategy == .processPaste ? target.processIdentifier : nil)
        }
        Log.insertion.info("Inserted text using preserved-clipboard paste into \(bundleIdentifier, privacy: .public)")
    }

    /// Returns whether the target became the frontmost app.
    private func activateAndWait(for target: NSRunningApplication) async throws -> Bool {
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
                // Give the app a moment to restore keyboard focus to its field.
                try await Task.sleep(for: .milliseconds(80))
                return true
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        Log.insertion.warning("Target application did not become frontmost before insertion")
        return false
    }

    private func insertUsingAccessibility(_ text: String) -> Bool {
        let system = AXUIElementCreateSystemWide()
        var focusedApplication: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(
                system,
                kAXFocusedApplicationAttribute as CFString,
                &focusedApplication
            ) == .success, let application = focusedApplication
        else { return false }

        var focusedElement: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(
                application as! AXUIElement,
                kAXFocusedUIElementAttribute as CFString,
                &focusedElement
            ) == .success, let element = focusedElement
        else { return false }

        return AXUIElementSetAttributeValue(
            element as! AXUIElement,
            kAXSelectedTextAttribute as CFString,
            text as CFTypeRef
        ) == .success
    }

    private static func pressCommandV(in process: pid_t?) throws {
        let vKey: CGKeyCode = 9
        guard let source = CGEventSource(stateID: .combinedSessionState),
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        else {
            throw TextInsertionError.pasteFailed
        }
        for event in [keyDown, keyUp] {
            event.flags = .maskCommand
            if let process {
                event.postToPid(process)
            } else {
                event.post(tap: .cghidEventTap)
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
        // Dictated text stays on this Mac: Universal Clipboard would offer it to nearby devices.
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        var ownedChangeCount = pasteboard.changeCount
        let restore = {
            // Never overwrite a clipboard change made by the user.
            if pasteboard.changeCount == ownedChangeCount { snapshot.restore(to: pasteboard) }
        }
        defer {
            pendingRestore = nil
            restore()
        }
        guard pasteboard.writeObjects([temporaryItem(text)]) else { throw TextInsertionError.pasteFailed }
        ownedChangeCount = pasteboard.changeCount
        let delay = restoreDelay / .seconds(1)
        pendingRestore = (Date().addingTimeInterval(delay), restore)
        try Task.checkCancellation()
        try await performPaste()
        onDelivered()
        pendingRestore = (Date().addingTimeInterval(delay), restore)
        try await Task.sleep(for: restoreDelay)
    }

    func finishClipboardRestore() {
        guard let pending = Self.pendingRestore else { return }
        Self.pendingRestore = nil
        // No task gets to run again after the app has agreed to quit.
        Thread.sleep(until: pending.due)
        pending.restore()
    }

    /// Clipboard managers that follow nspasteboard.org skip items with these markers.
    private static func temporaryItem(_ text: String) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        for marker in ["org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"] {
            item.setData(Data(), forType: NSPasteboard.PasteboardType(marker))
        }
        return item
    }
}
