import AppKit
import Combine
import SwiftUI

// MARK: - Presentation

/// What the Aura overlay says and which elements it shows for one moment of a session.
/// Kept free of drawing code so the state mapping can be unit-tested.
struct AuraPresentation: Equatable {
    enum Tone: Equatable {
        case dictation, prompt, success, notice, error, canceled
    }

    enum Glyph: Equatable {
        case voice
        case spinner
        case symbol(String)
        case cancel
    }

    enum Accessory: Equatable {
        case modeToggle
        /// Push-to-talk cannot switch modes, so it only names the current one.
        case modeBadge
        case cancelKey(String)
        case none
    }

    struct Hint: Equatable {
        let key: String
        let label: String
        var isModeSwitch = false

        /// VoiceOver reads key symbols literally ("up arrowhead"), so name them.
        var spokenKey: String {
            key.split(separator: " ").map { part in
                switch part {
                case "⏎": return "Return"
                case "esc": return "Escape"
                case "fn": return "Function"
                case "⌃": return "Control"
                case "⌥": return "Option"
                case "⇧": return "Shift"
                case "⌘": return "Command"
                default: return String(part)
                }
            }.joined(separator: " ")
        }
    }

    let tone: Tone
    let title: String
    let subtitle: String
    let glyph: Glyph
    let accessory: Accessory
    let hints: [Hint]
    /// Live recording timer, counted from `AppModel.listeningStartedAt`.
    let showsLiveTimer: Bool
    /// Final recording length, shown struck through after a cancellation.
    let canceledElapsed: String?
    /// Whether the orb, rim and glow move continuously.
    let isAnimated: Bool

    init(
        phase: AppModel.Phase,
        mode: InputMode,
        isHandsFree: Bool,
        pushToTalkShortcut: String,
        cancellation: AppModel.CancellationSummary?
    ) {
        let isPrompt = mode == .promptInput
        let sessionTone: Tone = isPrompt ? .prompt : .dictation
        var accessory = Accessory.none
        var hints: [Hint] = []
        var showsLiveTimer = false
        var canceledElapsed: String?
        var isAnimated = false

        switch phase {
        case .idle, .listening:
            tone = sessionTone
            title = mode.title
            subtitle = isPrompt ? "AI polishes it into a clear prompt" : "Typed exactly as you say it"
            glyph = .voice
            showsLiveTimer = true
            // The hidden idle overlay must never keep the animation clock running.
            isAnimated = phase == .listening
            if isHandsFree {
                accessory = .modeToggle
                hints = [
                    Hint(key: "⏎", label: isPrompt ? "Polish & insert" : "Insert"),
                    Hint(key: "esc", label: "Cancel"),
                    Hint(key: "⌃", label: isPrompt ? "Back to Dictation" : "Switch to Prompt", isModeSwitch: true)
                ]
            } else {
                accessory = .modeBadge
                hints = [Hint(key: pushToTalkShortcut, label: isPrompt ? "Release to polish & insert" : "Release to insert")]
            }
        case .transcribing:
            tone = sessionTone
            title = phase.title
            subtitle = "Preserving every spoken language"
            glyph = .spinner
            isAnimated = true
        case .polishing:
            tone = .prompt
            title = phase.title
            subtitle = "Improving clarity, preserving your intent"
            glyph = .symbol("sparkles")
            isAnimated = true
        case .inserting:
            tone = sessionTone
            title = phase.title
            subtitle = "Returning to your text field"
            glyph = .symbol("text.cursor")
            isAnimated = true
        case .success:
            tone = .success
            title = phase.title
            subtitle = "Ready for the next thought"
            glyph = .symbol("checkmark")
        case .originalInserted:
            tone = .notice
            title = phase.title
            subtitle = "Prompt polishing unavailable · original used"
            glyph = .symbol("text.quote")
        case .canceled:
            tone = .canceled
            title = phase.title
            subtitle = "Audio deleted · nothing sent or inserted"
            glyph = .cancel
            accessory = .cancelKey(cancellation?.keyLabel ?? "esc")
            canceledElapsed = cancellation?.elapsed.map(Self.elapsedText)
        case .error(let message):
            tone = .error
            title = message
            // Messages already say what went wrong and what to do; a generic hint misleads.
            subtitle = ""
            glyph = .symbol("exclamationmark")
        }

        self.accessory = accessory
        self.hints = hints
        self.showsLiveTimer = showsLiveTimer
        self.canceledElapsed = canceledElapsed
        self.isAnimated = isAnimated
    }

    static func elapsedText(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}


// MARK: - Palette

enum AuraMetrics {
    static let capsule = CGSize(width: 392, height: 76)
    static let orbDiameter: CGFloat = 52
    static let hintHeight: CGFloat = 28
    static let hintSpacing: CGFloat = 12
    /// Transparent room around the capsule so the glow and shadow are never clipped.
    static let margin: CGFloat = 44
    static let windowSize = CGSize(
        width: capsule.width + margin * 2,
        height: capsule.height + hintSpacing + hintHeight + margin * 2
    )
}

private struct AuraPalette {
    enum Rim {
        /// A single bright arc orbiting the capsule.
        case comet(Color, Color)
        /// A full rotating spectrum.
        case spectrum([Color])
        case solid(Color)
    }

    let fill: Color
    let text: Color
    let glow: [Color]
    /// Horizontal inset of the glow from the capsule's ends.
    var glowInset: CGFloat = 44
    var glowOpacity: ClosedRange<Double> = 0.45...0.55
    var breathPeriod: Double = 2.8
    var orbCenter = UnitPoint(x: 0.32, y: 0.28)
    let orb: [Gradient.Stop]
    var orbShade = Color.black.opacity(0.4)
    let swirl: [Color]?
    var swirlPeriod: Double = 7
    let rim: Rim
    var rimPeriod: Double = 5
    let accent: Color
    let ripple: Color

    static let dictationThumb = [Color.aura(0x67F0FF), Color.aura(0x2F6BFF)]
    static let promptThumb = [Color.aura(0xC084FC), Color.aura(0xF472B6), Color.aura(0xFBBF24)]

    static func forTone(_ tone: AuraPresentation.Tone) -> AuraPalette {
        switch tone {
        case .dictation:
            return AuraPalette(
                fill: Color(red: 15 / 255, green: 17 / 255, blue: 24 / 255).opacity(0.95),
                text: .aura(0xF5F8FF),
                glow: [.aura(0x22D3EE), .aura(0x3B82F6), .aura(0x2DD4BF)],
                glowInset: 40,
                glowOpacity: 0.5...0.85,
                orb: stops([(0xC9FCFF, 0), (0x3FD9FF, 0.26), (0x2563EB, 0.66), (0x0A1238, 1)]),
                orbShade: .aura(0x050A28, 0.5),
                swirl: [.aura(0x5EF2FF), .aura(0x2B59FF), .aura(0x3DF5C4), .aura(0x7FA8FF), .aura(0x5EF2FF)],
                rim: .comet(.aura(0x3BE3FF), .aura(0x5B8CFF)),
                accent: .aura(0x38D6FF),
                ripple: .aura(0x5EEAFF)
            )
        case .prompt:
            return AuraPalette(
                fill: Color(red: 20 / 255, green: 15 / 255, blue: 28 / 255).opacity(0.95),
                text: .aura(0xFBF5FF),
                glow: [.aura(0x8B5CF6), .aura(0xEC4899), .aura(0xF59E0B)],
                glowInset: 36,
                glowOpacity: 0.55...0.95,
                breathPeriod: 2.4,
                orb: stops([(0xFFE0F4, 0), (0xF472B6, 0.26), (0x8B5CF6, 0.64), (0x1A0B3A, 1)]),
                orbShade: .aura(0x1E0532, 0.5),
                swirl: [.aura(0xC084FC), .aura(0xFB7185), .aura(0xFBBF24), .aura(0x818CF8), .aura(0xC084FC)],
                swirlPeriod: 5,
                rim: .spectrum([.aura(0xA78BFA), .aura(0xF472B6), .aura(0xFBBF24), .aura(0x22D3EE), .aura(0xA78BFA)]),
                rimPeriod: 3.6,
                accent: .aura(0xEC4899),
                ripple: .aura(0xF472B6)
            )
        case .success:
            return AuraPalette(
                fill: Color(red: 12 / 255, green: 22 / 255, blue: 20 / 255).opacity(0.95),
                text: .aura(0xF2FFF8),
                glow: [.aura(0x10B981), .aura(0x34D399), .aura(0x2DD4BF)],
                orb: stops([(0xD1FAE5, 0), (0x34D399, 0.28), (0x059669, 0.66), (0x022C22, 1)]),
                swirl: [.aura(0x6EE7B7), .aura(0x10B981), .aura(0xA7F3D0), .aura(0x34D399), .aura(0x6EE7B7)],
                rim: .solid(.aura(0x34D399, 0.45)),
                accent: .aura(0x34D399),
                ripple: .aura(0x34D399)
            )
        case .notice:
            return AuraPalette(
                fill: Color(red: 24 / 255, green: 19 / 255, blue: 12 / 255).opacity(0.95),
                text: .aura(0xFFF8EC),
                glow: [.aura(0xF59E0B), .aura(0xFB923C)],
                orb: stops([(0xFEF3C7, 0), (0xFBBF24, 0.28), (0xD97706, 0.66), (0x2A1503, 1)]),
                swirl: [.aura(0xFCD34D), .aura(0xF59E0B), .aura(0xFDE68A), .aura(0xFB923C), .aura(0xFCD34D)],
                rim: .solid(.aura(0xFBBF24, 0.4)),
                accent: .aura(0xF59E0B),
                ripple: .aura(0xF59E0B)
            )
        case .error:
            return AuraPalette(
                fill: Color(red: 26 / 255, green: 15 / 255, blue: 13 / 255).opacity(0.95),
                text: .aura(0xFFF3EE),
                glow: [.aura(0xF97316), .aura(0xEF4444)],
                orb: stops([(0xFFEDD5, 0), (0xFB923C, 0.28), (0xEA580C, 0.66), (0x2A0E03, 1)]),
                swirl: [.aura(0xFDBA74), .aura(0xF97316), .aura(0xFCA5A5), .aura(0xEA580C), .aura(0xFDBA74)],
                rim: .solid(.aura(0xFB923C, 0.45)),
                accent: .aura(0xF97316),
                ripple: .aura(0xF97316)
            )
        case .canceled:
            return AuraPalette(
                fill: Color(red: 19 / 255, green: 19 / 255, blue: 23 / 255).opacity(0.96),
                text: .aura(0xF2F2F4),
                glow: [.aura(0xFF5A3C), .aura(0xFF5A3C)],
                glowInset: 60,
                glowOpacity: 0.16...0.75,
                orbCenter: UnitPoint(x: 0.34, y: 0.28),
                orb: stops([(0x666975, 0), (0x33353D, 0.58), (0x1C1D22, 1)]),
                swirl: nil,
                rim: .solid(.white.opacity(0.11)),
                accent: .aura(0xFF5A3C),
                ripple: .clear
            )
        }
    }

    private static func stops(_ values: [(UInt32, CGFloat)]) -> [Gradient.Stop] {
        values.map { Gradient.Stop(color: .aura($0.0), location: $0.1) }
    }
}

private extension Color {
    static func aura(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Angles stay small even though the clock counts seconds since 2001;
/// huge angles lose precision in the renderer and collapse gradients to one color.
private func rotation(_ time: TimeInterval, period: Double) -> Angle {
    .degrees((time / period).truncatingRemainder(dividingBy: 1) * 360)
}

/// A 0...1 sine wave with the given period.
private func wave(_ time: TimeInterval, period: Double, offset: Double = 0) -> Double {
    let cycle = ((time + offset) / period).truncatingRemainder(dividingBy: 1)
    return (sin(cycle * 2 * .pi) + 1) / 2
}

// MARK: - Overlay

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
private struct AuraCapsule: View {
    let presentation: AuraPresentation
    let palette: AuraPalette
    let mode: InputMode
    let level: Double
    let listeningStartedAt: Date?
    let cancellation: AppModel.CancellationSummary?
    let modeSwitchCount: Int
    let animates: Bool

    /// Transcribing, polishing and inserting spin faster than listening.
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
                    LinearGradient(colors: [.white.opacity(0.09), .white.opacity(0)], startPoint: .top, endPoint: .center),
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
            shape.opacity(palette.glowOpacity.lowerBound + (palette.glowOpacity.upperBound - palette.glowOpacity.lowerBound) * 0.4)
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
                        .fill(LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .center))
                )
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.12)))
        case .none:
            EmptyView()
        }
    }
}

private struct BreathingGlow<Content: View>: View {
    let content: Content
    let range: ClosedRange<Double>
    let period: Double
    @State private var inhaled = false

    var body: some View {
        content
            .opacity(inhaled ? range.upperBound : range.lowerBound)
            .scaleEffect(inhaled ? 1.03 : 0.98)
            .onAppear {
                withAnimation(.easeInOut(duration: period / 2).repeatForever(autoreverses: true)) { inhaled = true }
            }
    }
}

private struct FadingGlow<Content: View>: View {
    let content: Content
    let range: ClosedRange<Double>
    @State private var faded = false

    var body: some View {
        content
            .opacity(faded ? range.lowerBound : range.upperBound)
            .onAppear {
                withAnimation(.easeOut(duration: 1.4)) { faded = true }
            }
    }
}

private struct AuraRim: View {
    let rim: AuraPalette.Rim
    let period: Double
    let animates: Bool

    var body: some View {
        ZStack {
            Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 1.5)
            switch rim {
            case .solid(let color):
                Capsule().strokeBorder(color, lineWidth: 1)
            case .comet, .spectrum:
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animates)) { context in
                    // Rotating a fixed gradient is a transform, so the gradient itself is not redrawn.
                    gradient
                        .frame(width: 420, height: 420)
                        .rotationEffect(rotation(context.date.timeIntervalSinceReferenceDate, period: period))
                        .transaction { $0.animation = nil }
                        .frame(width: AuraMetrics.capsule.width, height: AuraMetrics.capsule.height)
                        .mask(Capsule().strokeBorder(Color.white, lineWidth: 1.5))
                }
            }
        }
        .frame(width: AuraMetrics.capsule.width, height: AuraMetrics.capsule.height)
        .allowsHitTesting(false)
    }

    private var gradient: AngularGradient {
        switch rim {
        case .comet(let head, let tail):
            return AngularGradient(
                gradient: Gradient(stops: [
                    .init(color: head.opacity(0), location: 0),
                    .init(color: head.opacity(0), location: 0.53),
                    .init(color: head, location: 0.75),
                    .init(color: tail, location: 0.89),
                    .init(color: tail.opacity(0), location: 1)
                ]),
                center: .center
            )
        case .spectrum(let colors):
            return AngularGradient(colors: colors, center: .center)
        case .solid(let color):
            return AngularGradient(colors: [color, color], center: .center)
        }
    }
}

private struct AuraOrb: View {
    let palette: AuraPalette
    let glyph: AuraPresentation.Glyph
    let level: Double
    let animates: Bool
    let isWorking: Bool
    let showsSparkles: Bool

    private static let barHeights: [CGFloat] = [12, 20, 26, 18, 11]
    private static let barPeriods: [Double] = [0.9, 1.1, 0.8, 1.2, 0.95]
    private static let barOffsets: [Double] = [0.4, 0.1, 0.6, 0.3, 0.7]

    private var energy: Double { min(1, max(0, level) * 1.6) }

    var body: some View {
        let diameter = AuraMetrics.orbDiameter
        ZStack {
            // Drawn once: the colored halo around the orb.
            Circle()
                .fill(palette.fill)
                .frame(width: diameter, height: diameter)
                .shadow(color: palette.accent.opacity(0.55), radius: 11)
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animates)) { context in
                frame(time: context.date.timeIntervalSinceReferenceDate)
            }
        }
        .frame(width: diameter, height: diameter)
    }

    private func frame(time: TimeInterval) -> some View {
        let diameter = AuraMetrics.orbDiameter
        let breath = glyph == .voice ? 1 + 0.06 * energy + 0.012 * (wave(time, period: 1.4) * 2 - 1) : 1
        return ZStack {
            if glyph == .voice && animates { ripple(time: time) }
            core(time: time)
                .frame(width: diameter, height: diameter)
                .scaleEffect(breath)
            if showsSparkles { sparkles(time: time) }
        }
    }

    private func core(time: TimeInterval) -> some View {
        ZStack {
            Circle().fill(RadialGradient(
                gradient: Gradient(stops: palette.orb),
                center: palette.orbCenter,
                startRadius: 0,
                endRadius: AuraMetrics.orbDiameter
            ))
            if let swirl = palette.swirl {
                AngularGradient(colors: swirl, center: .center)
                    .frame(width: 88, height: 88)
                    .blur(radius: 10)
                    .rotationEffect(rotation(time, period: isWorking ? 2.4 : palette.swirlPeriod))
                    .transaction { $0.animation = nil }
                    .opacity(0.62)
                    .blendMode(.screen)
            }
            LinearGradient(colors: [.clear, palette.orbShade], startPoint: .center, endPoint: .bottom)
            glyphView(time: time)
            Circle().fill(RadialGradient(
                colors: [.white.opacity(0.6), .white.opacity(0)],
                center: UnitPoint(x: 0.3, y: 0.22),
                startRadius: 0,
                endRadius: 17
            ))
        }
        .frame(width: AuraMetrics.orbDiameter, height: AuraMetrics.orbDiameter)
        .compositingGroup()
        .clipShape(Circle())
    }

    @ViewBuilder
    private func glyphView(time: TimeInterval) -> some View {
        switch glyph {
        case .voice:
            HStack(spacing: 2.5) {
                ForEach(0..<Self.barHeights.count, id: \.self) { index in
                    Capsule()
                        .fill(.white.opacity(0.95))
                        .frame(width: 3, height: Self.barHeights[index])
                        .scaleEffect(x: 1, y: barScale(index, time: time), anchor: .center)
                        .transaction { $0.animation = nil }
                }
            }
        case .spinner:
            Circle()
                .trim(from: 0, to: 0.7)
                .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .frame(width: 18, height: 18)
                .rotationEffect(rotation(time, period: 0.9))
                .transaction { $0.animation = nil }
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .scaleEffect(animates ? 0.93 + 0.14 * wave(time, period: 1.3) : 1)
                .transaction { $0.animation = nil }
        case .cancel:
            EmptyView()
        }
    }

    /// Bars idle gently in silence and reach full height with a loud voice.
    private func barScale(_ index: Int, time: TimeInterval) -> CGFloat {
        let oscillation = animates ? wave(time, period: Self.barPeriods[index], offset: Self.barOffsets[index]) : 0.5
        let drive = 0.3 * oscillation + 0.7 * energy * (0.55 + 0.45 * oscillation)
        return CGFloat(min(1, 0.3 + 0.7 * drive))
    }

    private func ripple(time: TimeInterval) -> some View {
        let progress = (time / 2.4).truncatingRemainder(dividingBy: 1)
        let eased = 1 - pow(1 - progress, 3)
        return Circle()
            .stroke(palette.ripple.opacity(0.8), lineWidth: 1.5)
            .frame(width: AuraMetrics.orbDiameter, height: AuraMetrics.orbDiameter)
            .scaleEffect(1 + 0.45 * eased)
            .opacity(1 - progress)
            .transaction { $0.animation = nil }
    }

    private func sparkles(time: TimeInterval) -> some View {
        ZStack {
            sparkle(size: 9, color: .aura(0xFFE7F7), at: CGPoint(x: 32.5, y: 3.5), phase: 0, time: time)
            sparkle(size: 7, color: .aura(0xFDE68A), at: CGPoint(x: 61.5, y: 43.5), phase: 0.5, time: time)
            sparkle(size: 6, color: .aura(0xDDD6FE), at: CGPoint(x: 9, y: 53), phase: 1.1, time: time)
        }
        .frame(width: 66, height: 66)
        .rotationEffect(rotation(time, period: 6))
        .transaction { $0.animation = nil }
    }

    private func sparkle(size: CGFloat, color: Color, at point: CGPoint, phase: Double, time: TimeInterval) -> some View {
        let twinkle = animates ? wave(time, period: 1.6, offset: phase) : 1
        return SparkleShape()
            .fill(color)
            .frame(width: size, height: size)
            .scaleEffect(0.6 + 0.4 * twinkle)
            .opacity(0.25 + 0.75 * twinkle)
            .position(point)
    }
}

private struct CanceledOrb: View {
    let palette: AuraPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    var body: some View {
        let isSettled = settled || reduceMotion
        Circle()
            .fill(RadialGradient(gradient: Gradient(stops: palette.orb), center: palette.orbCenter, startRadius: 0, endRadius: 40))
            .overlay(Circle().strokeBorder(.white.opacity(0.09), lineWidth: 1))
            .overlay(
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.aura(0xECEDF1))
            )
            .frame(width: 40, height: 40)
            .background(Circle().fill(.white.opacity(0.03)).padding(-6))
            .scaleEffect(isSettled ? 1 : 1.18)
            .brightness(isSettled ? 0 : 0.25)
            .frame(width: AuraMetrics.orbDiameter, height: AuraMetrics.orbDiameter)
            .onAppear {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.62).delay(0.05)) { settled = true }
            }
    }
}

/// Drains over the time the cancellation stays on screen, measured from the cancel itself
/// so it reaches zero exactly when the overlay hides.
private struct CountdownBar: View {
    let startedAt: Date
    let duration: TimeInterval
    @State private var remaining: CGFloat

    init(startedAt: Date, duration: TimeInterval) {
        self.startedAt = startedAt
        self.duration = duration
        let left = max(0, duration - Date().timeIntervalSince(startedAt))
        _remaining = State(initialValue: duration > 0 ? CGFloat(left / duration) : 0)
    }

    var body: some View {
        Capsule()
            .fill(.white.opacity(0.08))
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(.white.opacity(0.5))
                        .frame(width: proxy.size.width * remaining)
                }
            }
            .frame(height: 2)
            .onAppear {
                let left = max(0, duration - Date().timeIntervalSince(startedAt))
                withAnimation(.linear(duration: left)) { remaining = 0 }
            }
    }
}

private struct AuraModeToggle: View {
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
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.68), value: modeSwitchCount)
        .animation(nil, value: mode)
        .accessibilityHidden(true)
    }

    private func thumb(_ colors: [Color]) -> some View {
        Circle()
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0)], startPoint: .top, endPoint: .center),
                lineWidth: 1
            ))
            .frame(width: 30, height: 30)
    }

    private func icon(_ name: String, active: Bool) -> some View {
        Image(systemName: name)
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(active ? Color.white : palette.text.opacity(0.5))
            .frame(width: 30, height: 30)
    }
}

private struct AuraModeBadge: View {
    let mode: InputMode
    let palette: AuraPalette

    var body: some View {
        let isPrompt = mode == .promptInput
        Circle()
            .fill(LinearGradient(
                colors: isPrompt ? AuraPalette.promptThumb : AuraPalette.dictationThumb,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ))
            .overlay(Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0)], startPoint: .top, endPoint: .center),
                lineWidth: 1
            ))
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

private struct AuraHints: View {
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
                    .background(palette.accent.opacity(0.6 * flash), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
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

/// Fades new copy in with a slight rise whenever `trigger` changes.
private struct RiseIn<Trigger: Equatable & Sendable>: ViewModifier {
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

/// Four-point star used for the Prompt input sparkles.
private struct SparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let dx = rect.width * 0.06
        let dy = rect.height * 0.06
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY), control: CGPoint(x: center.x + dx, y: center.y - dy))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: center.x + dx, y: center.y + dy))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.midY), control: CGPoint(x: center.x - dx, y: center.y + dy))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: center.x - dx, y: center.y - dy))
        path.closeSubpath()
        return path
    }
}

// MARK: - Window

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
        panel.setFrameOrigin(NSPoint(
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
                    .priority: NSAccessibilityPriorityLevel.high.rawValue
                ]
            )
        default:
            break
        }
    }
}
