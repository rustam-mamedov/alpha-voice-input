import AppKit
import SwiftUI

@MainActor
final class TranscriptionHistoryWindowController: NSWindowController {
    init(store: TranscriptionHistoryStore, analytics: UsageAnalyticsStore) {
        let hostingController = NSHostingController(
            rootView: TranscriptionHistoryView(store: store, analytics: analytics)
        )
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Transcription History"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.setContentSize(NSSize(width: 920, height: 640))
        window.minSize = NSSize(width: 800, height: 540)
        window.setFrameAutosaveName("TranscriptionHistoryWindow")
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(using presenter: AppWindowPresenter) {
        presenter.present(self)
    }
}
