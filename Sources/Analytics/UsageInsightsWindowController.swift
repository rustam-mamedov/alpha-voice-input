import AppKit
import SwiftUI

@MainActor
final class UsageInsightsWindowController: NSWindowController {
    init(store: UsageAnalyticsStore, settings: AppSettings) {
        let hostingController = NSHostingController(
            rootView: UsageInsightsView(store: store, settings: settings)
        )
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Usage Insights"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.setContentSize(NSSize(width: 980, height: 760))
        window.minSize = NSSize(width: 840, height: 620)
        window.setFrameAutosaveName("UsageInsightsWindow")
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(using presenter: AppWindowPresenter) {
        presenter.present(self)
        window?.makeFirstResponder(nil)
    }
}
