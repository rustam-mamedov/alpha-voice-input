import AppKit
import Combine
import SwiftUI

/// Tracks each fresh presentation of the history window. The window itself is
/// reused (`isReleasedWhenClosed = false`), so without a new token SwiftUI keeps
/// the previous session's list scroll offset and selection.
@MainActor
final class TranscriptionHistorySession: ObservableObject {
    @Published private(set) var token = UUID()

    func startNewSession() {
        token = UUID()
    }
}

@MainActor
final class TranscriptionHistoryWindowController: NSWindowController {
    private let session: TranscriptionHistorySession

    init(store: TranscriptionHistoryStore, analytics: UsageAnalyticsStore) {
        let session = TranscriptionHistorySession()
        self.session = session
        let hostingController = NSHostingController(
            rootView: TranscriptionHistoryView(store: store, analytics: analytics, session: session)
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
        // Only reset when the window is actually being re-opened; re-selecting
        // the menu item while it is already on screen should not jump the list.
        if window?.isVisible != true {
            session.startNewSession()
        }
        presenter.present(self)
    }
}
