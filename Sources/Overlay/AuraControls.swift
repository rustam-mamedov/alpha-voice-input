import SwiftUI

struct AuraModeToggle: View {
    let mode: InputMode
    let palette: AuraPalette
    let modeSwitchCount: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isPrompt: Bool { mode == .promptInput }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(.white.opacity(0.06))
                .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
            ZStack {
                thumb(AuraPalette.dictationThumb).opacity(isPrompt ? 0 : 1)
                thumb(AuraPalette.promptThumb).opacity(isPrompt ? 1 : 0)
            }
            .shadow(color: palette.accent.opacity(0.65), radius: 7)
            .offset(x: isPrompt ? 37 : 3)
            HStack(spacing: 4) {
                icon("waveform", active: !isPrompt)
                icon("sparkles", active: isPrompt)
            }
            .padding(.horizontal, 3)
        }
        .frame(width: 70, height: 36)
        // Only a Control tap slides the thumb; a new session simply starts in its mode.
        .animation(
            reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.68),
            value: modeSwitchCount
        )
        .animation(nil, value: mode)
        .accessibilityHidden(true)
    }

    private func thumb(_ colors: [Color]) -> some View {
        Circle()
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.5), .white.opacity(0)], startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
            )
            .frame(width: 30, height: 30)
    }

    private func icon(_ name: String, active: Bool) -> some View {
        Image(systemName: name)
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(active ? Color.white : palette.text.opacity(0.5))
            .frame(width: 30, height: 30)
    }
}

struct AuraModeBadge: View {
    let mode: InputMode
    let palette: AuraPalette

    var body: some View {
        let isPrompt = mode == .promptInput
        Circle()
            .fill(
                LinearGradient(
                    colors: isPrompt ? AuraPalette.promptThumb : AuraPalette.dictationThumb,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.5), .white.opacity(0)], startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
            )
            .overlay(
                Image(systemName: isPrompt ? "sparkles" : "waveform")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .frame(width: 30, height: 30)
            .shadow(color: palette.accent.opacity(0.65), radius: 7)
            .frame(width: 36, height: 36)
            .background(Circle().fill(.white.opacity(0.06)))
            .overlay(Circle().strokeBorder(.white.opacity(0.08), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

struct AuraHints: View {
    let hints: [AuraPresentation.Hint]
    let palette: AuraPalette
    let modeSwitchCount: Int

    var body: some View {
        HStack(spacing: 14) {
            ForEach(hints, id: \.key) { hint in
                HStack(spacing: 6) {
                    keycap(hint)
                    Text(hint.label)
                        .modifier(RiseIn(trigger: hint.label))
                }
            }
        }
        .transaction { $0.animation = nil }
        .font(.system(size: 11.5, weight: .medium, design: .rounded))
        .foregroundStyle(palette.text.opacity(0.74))
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: AuraMetrics.hintHeight)
        .background(Capsule().fill(palette.fill.opacity(0.84)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.07), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func keycap(_ hint: AuraPresentation.Hint) -> some View {
        let cap = Text(hint.key)
            .font(.system(size: 10.5, weight: .bold, design: .rounded))
            .foregroundStyle(palette.text)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.12)))
            .accessibilityLabel(hint.spokenKey)
        if hint.isModeSwitch {
            // Flash the Control keycap each time a tap switches the mode.
            cap.keyframeAnimator(initialValue: 0.0, trigger: modeSwitchCount) { content, flash in
                content
                    .background(
                        palette.accent.opacity(0.6 * flash), in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .shadow(color: palette.accent.opacity(0.85 * flash), radius: 7 * flash)
            } keyframes: { _ in
                CubicKeyframe(1, duration: 0.08)
                CubicKeyframe(0, duration: 1.3)
            }
        } else {
            cap
        }
    }
}
