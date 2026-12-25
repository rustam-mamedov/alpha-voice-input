import AppKit

/// Gives the menu-bar app a normal macOS window lifecycle while a user-facing
/// window is open. This makes Settings and onboarding reachable from the Dock
/// and Command-Tab without leaving a permanent Dock icon behind.
@MainActor
final class AppWindowPresenter: NSObject {
    private let trackedWindows = NSHashTable<NSWindow>.weakObjects()
    private weak var mostRecentWindow: NSWindow?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: nil
        )
    }

    func present(_ controller: NSWindowController, center: Bool = false) {
        guard let window = controller.window else { return }

        trackedWindows.add(window)
        mostRecentWindow = window
        window.hidesOnDeactivate = false
        window.isExcludedFromWindowsMenu = false

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if center && !window.isVisible { window.center() }
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
    }

    func bringVisibleWindowsForward() {
        let visibleWindows = trackedWindows.allObjects.filter(\.isVisible)
        guard !visibleWindows.isEmpty else { return }

        for window in visibleWindows where window !== mostRecentWindow {
            window.orderFront(nil)
        }
        if let mostRecentWindow, mostRecentWindow.isVisible {
            mostRecentWindow.makeKeyAndOrderFront(nil)
        } else {
            visibleWindows.last?.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else { return }
        if mostRecentWindow === closingWindow {
            mostRecentWindow = trackedWindows.allObjects.first {
                $0 !== closingWindow && $0.isVisible
            }
        }

        // willClose is delivered before isVisible changes. Re-evaluate on the
        // next run-loop turn so we only hide the Dock icon after the last real
        // app window has disappeared.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let hasVisibleWindow = self.trackedWindows.allObjects.contains(where: \.isVisible)
            if !hasVisibleWindow {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
