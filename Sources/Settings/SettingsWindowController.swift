import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController {
    init(rootView: SettingsView) {
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Alpha Voice Input Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(using presenter: AppWindowPresenter) {
        presenter.present(self, center: true)
        window?.makeFirstResponder(nil)
    }
}
