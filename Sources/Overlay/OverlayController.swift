import AppKit
import Combine
import SwiftUI

@MainActor
final class OverlayController {
    private let panel: NSPanel
    private var cancellable: AnyCancellable?

    init(model: AppModel, settings: AppSettings) {
        let hosting = NSHostingController(rootView: RecordingIndicatorView(model: model, settings: settings))
        hosting.view.frame = NSRect(origin: .zero, size: AuraMetrics.windowSize)
        panel = NSPanel(
            contentRect: hosting.view.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hosting
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        cancellable = model.$phase.sink { [weak self] phase in
            guard let self else { return }
            if phase.showsOverlay {
                self.positionAndShow()
            } else {
                self.panel.orderOut(nil)
            }
            Self.announceOutcome(phase)
        }
    }

    private func positionAndShow() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let panelFrame = panel.frame
        // The transparent margin sits below the hint row, so the visible hints end ~46 pt above the Dock.
        panel.setFrameOrigin(
            NSPoint(
                x: frame.midX - panelFrame.width / 2,
                y: frame.minY + 2
            ))
        panel.orderFrontRegardless()
    }

    /// Spoken only once recording has ended, so VoiceOver never talks into the microphone.
    private static func announceOutcome(_ phase: AppModel.Phase) {
        switch phase {
        case .canceled, .success, .originalInserted, .error:
            NSAccessibility.post(
                element: NSApplication.shared,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: phase.title,
                    .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ]
            )
        default:
            break
        }
    }
}
