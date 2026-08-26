import AppKit
import Combine
import SwiftUI

@MainActor
final class OnboardingFlowModel: ObservableObject {
    @Published var step: Int

    init(step: Int) {
        self.step = max(0, min(4, step))
    }
}

@MainActor
final class OnboardingWindowController: NSWindowController {
    let flow: OnboardingFlowModel

    init(flow: OnboardingFlowModel, rootView: OnboardingView) {
        self.flow = flow
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Welcome to Alpha Voice Input"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.setContentSize(NSSize(width: 920, height: 660))
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(fromBeginning: Bool, using presenter: AppWindowPresenter) {
        if fromBeginning { flow.step = 0 }
        presenter.present(self, center: true)
    }
}
