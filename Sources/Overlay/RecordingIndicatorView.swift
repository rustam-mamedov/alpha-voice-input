import SwiftUI

struct RecordingIndicatorView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let presentation = AuraPresentation(
            phase: model.phase,
            mode: model.sessionInputMode,
            isHandsFree: model.isHandsFreeRecording,
            pushToTalkShortcut: settings.pushToTalkShortcut.compactDisplayString,
            cancellation: model.lastCancellation
        )
        let palette = AuraPalette.forTone(presentation.tone)

        VStack(spacing: AuraMetrics.hintSpacing) {
            AuraCapsule(
                presentation: presentation,
                palette: palette,
                mode: model.sessionInputMode,
                level: model.audioLevel,
                listeningStartedAt: model.listeningStartedAt,
                cancellation: model.lastCancellation,
                modeSwitchCount: model.modeSwitchCount,
                animates: presentation.isAnimated && !reduceMotion
            )
            AuraHints(hints: presentation.hints, palette: palette, modeSwitchCount: model.modeSwitchCount)
                .opacity(presentation.hints.isEmpty ? 0 : 1)
        }
        .padding(AuraMetrics.margin)
        .frame(width: AuraMetrics.windowSize.width, height: AuraMetrics.windowSize.height, alignment: .top)
        .environment(\.colorScheme, .dark)
        // Changes made while hidden (into .idle) apply instantly, so a quick retry
        // never appears mid-crossfade from the previous state.
        .animation(model.phase.showsOverlay ? .easeInOut(duration: 0.35) : nil, value: presentation.tone)
        .animation(model.phase.showsOverlay ? .spring(response: 0.36, dampingFraction: 0.82) : nil, value: model.phase)
    }
}

/// Only the orb and the rim redraw every frame; text, controls, glow and shadow
/// stay outside the animation clock so recording stays light on CPU.
struct AuraCapsule: View {
    let presentation: AuraPresentation
    let palette: AuraPalette
    let mode: InputMode
    let level: Double
    let listeningStartedAt: Date?
    let cancellation: AppModel.CancellationSummary?
    let modeSwitchCount: Int
    let animates: Bool

    /// Transcribing and polishing spin faster than listening.
    private var isWorking: Bool { presentation.isAnimated && presentation.glyph != .voice }

    var body: some View {
        ZStack {
            glow
            Capsule()
                .fill(palette.fill)
                .shadow(color: .black.opacity(0.55), radius: 18, y: 12)
            HStack(spacing: 14) {
                orb
                text.layoutPriority(1)
                Spacer(minLength: 0)
                accessory
            }
            .padding(.leading, 12.5)
            .padding(.trailing, 11.5)
            .frame(width: AuraMetrics.capsule.width, height: AuraMetrics.capsule.height)
            .overlay(alignment: .bottom) {
                if presentation.tone == .canceled, let cancellation {
                    CountdownBar(startedAt: cancellation.canceledAt, duration: AppModel.canceledDisplayDuration)
                        .id(cancellation.canceledAt)
                        .padding(.horizontal, 40)
                        .padding(.bottom, 6)
                }
            }
            .clipShape(Capsule())
            AuraRim(rim: palette.rim, period: isWorking ? 2.2 : palette.rimPeriod, animates: animates)
            Capsule()
                .inset(by: 1.5)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.09), .white.opacity(0)], startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
        }
        .frame(width: AuraMetrics.capsule.width, height: AuraMetrics.capsule.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [presentation.title, presentation.subtitle].filter { !$0.isEmpty }.joined(separator: ". ")
        )
    }

    // MARK: Glow

    @ViewBuilder
    private var glow: some View {
        let shape = Capsule()
            .fill(LinearGradient(colors: palette.glow, startPoint: .leading, endPoint: .trailing))
            .frame(width: AuraMetrics.capsule.width - palette.glowInset * 2, height: AuraMetrics.capsule.height - 6)
            .blur(radius: 22)
            .offset(y: 9)
        if presentation.tone == .canceled {
            FadingGlow(content: shape, range: palette.glowOpacity)
                .id(cancellation?.canceledAt)
        } else if animates {
            BreathingGlow(content: shape, range: palette.glowOpacity, period: palette.breathPeriod)
        } else {
            shape.opacity(
                palette.glowOpacity.lowerBound + (palette.glowOpacity.upperBound - palette.glowOpacity.lowerBound) * 0.4
            )
        }
    }

    // MARK: Orb

    @ViewBuilder
    private var orb: some View {
        if presentation.glyph == .cancel {
            CanceledOrb(palette: palette)
                .id(cancellation?.canceledAt)
        } else {
            AuraOrb(
                palette: palette,
                glyph: presentation.glyph,
                level: presentation.glyph == .voice ? level : 0,
                animates: animates,
                isWorking: isWorking,
                showsSparkles: presentation.tone == .prompt && presentation.glyph == .voice
            )
        }
    }

    // MARK: Text

    private var text: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(presentation.title)
                    .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                    .tracking(-0.15)
                    .foregroundStyle(palette.text)
                    .lineLimit(presentation.tone == .error ? 2 : 1)
                    .minimumScaleFactor(0.75)
                    .modifier(RiseIn(trigger: presentation.title))
                timer
            }
            if !presentation.subtitle.isEmpty {
                Text(presentation.subtitle)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.text.opacity(0.66))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .modifier(RiseIn(trigger: presentation.subtitle))
            }
        }
        // Text swaps instantly and then rises in; a crossfade would overlap old and new copy.
        .transaction { $0.animation = nil }
    }

    @ViewBuilder
    private var timer: some View {
        let style = Font.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit()
        if presentation.showsLiveTimer, let start = listeningStartedAt {
            TimelineView(.periodic(from: start, by: 1)) { context in
                Text(AuraPresentation.elapsedText(context.date.timeIntervalSince(start)))
                    .font(style)
                    .foregroundStyle(palette.text.opacity(0.58))
            }
        } else if let elapsed = presentation.canceledElapsed {
            Text(elapsed)
                .font(style)
                .strikethrough()
                .foregroundStyle(palette.text.opacity(0.55))
        }
    }

    // MARK: Accessory

    @ViewBuilder
    private var accessory: some View {
        switch presentation.accessory {
        case .modeToggle:
            AuraModeToggle(mode: mode, palette: palette, modeSwitchCount: modeSwitchCount)
        case .modeBadge:
            AuraModeBadge(mode: mode, palette: palette)
        case .cancelKey(let label):
            Text(label)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(palette.text.opacity(0.78))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minWidth: 42, minHeight: 30)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .center))
                )
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.12)))
        case .none:
            EmptyView()
        }
    }
}

/// Fades new copy in with a slight rise whenever `trigger` changes.
struct RiseIn<Trigger: Equatable & Sendable>: ViewModifier {
    let trigger: Trigger
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let rise: CGFloat = reduceMotion ? 0 : 5
        return content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, progress in
            view
                .opacity(progress)
                .offset(y: rise * (1 - progress))
        } keyframes: { _ in
            MoveKeyframe(0)
            LinearKeyframe(1, duration: 0.25, timingCurve: .easeOut)
        }
    }
}
