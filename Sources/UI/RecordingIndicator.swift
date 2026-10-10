import AppKit
import Combine
import SwiftUI

private struct LiveWaveform: View {
    let level: Double
    private let weights: [Double] = [0.42, 0.68, 0.9, 1, 0.78, 0.56, 0.36]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(Array(weights.enumerated()), id: \.offset) { index, weight in
                    let movement = (sin(time * 8 + Double(index) * 0.8) + 1) * 0.06
                    let amplitude = max(0.14, min(1, level * weight * 1.65 + movement))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.cyan.opacity(0.95), .blue, .indigo.opacity(0.9)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 3.5, height: 8 + amplitude * 24)
                }
            }
            .frame(width: 44, height: 38)
        }
    }
}

struct RecordingIndicatorView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 13) {
            statusVisual.frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 3) {
                Text(model.phase == .listening
                     ? "Listening · \(model.sessionInputMode.title)"
                     : model.phase.title)
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                if model.phase == .listening && model.isHandsFreeRecording {
                    Text("Tap Control to switch mode")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)

            if model.phase == .listening {
                Text(model.isHandsFreeRecording
                     ? settings.handsFreeShortcut.compactDisplayString
                     : settings.pushToTalkShortcut.compactDisplayString)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.10)))
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 15)
        .frame(width: 348, height: model.phase == .listening && model.isHandsFreeRecording ? 84 : 66)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.28), .white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .shadow(color: accent.opacity(0.16), radius: 25, y: 8)
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .padding(22)
        .animation(.spring(response: 0.36, dampingFraction: 0.82), value: model.phase)
        .animation(.easeOut(duration: 0.15), value: model.sessionInputMode)
    }

    @ViewBuilder
    private var statusVisual: some View {
        ZStack {
            Circle().fill(accent.opacity(0.13))
            Circle().stroke(accent.opacity(0.22), lineWidth: 1)

            switch model.phase {
            case .listening:
                LiveWaveform(level: model.audioLevel)
            case .transcribing, .polishing, .inserting:
                ProgressView().controlSize(.small).tint(accent)
            default:
                Image(systemName: model.phase.symbolName)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(accent)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
    }

    private var accent: Color {
        switch model.phase {
        case .listening: return .cyan
        case .transcribing: return .indigo
        case .polishing: return .indigo
        case .inserting: return .blue
        case .error: return .orange
        case .success: return .green
        case .originalInserted: return .orange
        case .idle: return .secondary
        }
    }

    private var subtitle: String {
        switch model.phase {
        case .listening:
            return model.isHandsFreeRecording
                ? "Enter to finish · Esc to cancel"
                : "Release the shortcut when you’re done"
        case .transcribing: return "Preserving every spoken language"
        case .polishing: return "Improving clarity, preserving your intent"
        case .inserting: return "Returning to your text field"
        case .success: return "Ready for the next thought"
        case .originalInserted: return "Prompt polishing unavailable · original used"
        case .error: return "Open the menu for Settings"
        case .idle:
            return "Hold \(settings.pushToTalkShortcut.compactDisplayString) or tap \(settings.handsFreeShortcut.compactDisplayString)"
        }
    }
}

@MainActor
final class OverlayController {
    private let panel: NSPanel
    private var cancellable: AnyCancellable?

    init(model: AppModel, settings: AppSettings) {
        let hosting = NSHostingController(rootView: RecordingIndicatorView(model: model, settings: settings))
        hosting.view.frame = NSRect(x: 0, y: 0, width: 392, height: 128)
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
        }
    }

    private func positionAndShow() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let panelFrame = panel.frame
        panel.setFrameOrigin(NSPoint(
            x: frame.midX - panelFrame.width / 2,
            y: frame.minY + 42
        ))
        panel.orderFrontRegardless()
    }
}
