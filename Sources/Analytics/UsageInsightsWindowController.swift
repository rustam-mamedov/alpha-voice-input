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
        resetScrollPosition()
    }

    private func resetScrollPosition() {
        guard let window else { return }
        window.makeFirstResponder(nil)

        // SwiftUI resolves its focus chain on the next run-loop turn. Resetting
        // the underlying clip view afterwards prevents the bottom action row
        // from becoming the initial viewport on macOS.
        DispatchQueue.main.async { [weak window] in
            guard let contentView = window?.contentView else { return }
            Self.scrollViews(in: contentView).forEach { scrollView in
                scrollView.contentView.scroll(to: .zero)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
    }

    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        var result = view.subviews.compactMap { $0 as? NSScrollView }
        for subview in view.subviews {
            result.append(contentsOf: scrollViews(in: subview))
        }
        return result
    }
}
