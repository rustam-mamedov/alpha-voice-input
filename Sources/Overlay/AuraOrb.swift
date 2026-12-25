import SwiftUI

struct AuraOrb: View {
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
            Circle().fill(
                RadialGradient(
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
            // Glyphs swap instantly: a crossfade would freeze the outgoing spinner once the clock pauses.
            glyphView(time: time)
                .transaction { $0.animation = nil }
            Circle().fill(
                RadialGradient(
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

    private func sparkle(size: CGFloat, color: Color, at point: CGPoint, phase: Double, time: TimeInterval) -> some View
    {
        let twinkle = animates ? wave(time, period: 1.6, offset: phase) : 1
        return SparkleShape()
            .fill(color)
            .frame(width: size, height: size)
            .scaleEffect(0.6 + 0.4 * twinkle)
            .opacity(0.25 + 0.75 * twinkle)
            .position(point)
    }
}

struct CanceledOrb: View {
    let palette: AuraPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    var body: some View {
        let isSettled = settled || reduceMotion
        Circle()
            .fill(
                RadialGradient(
                    gradient: Gradient(stops: palette.orb), center: palette.orbCenter, startRadius: 0, endRadius: 40)
            )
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
struct CountdownBar: View {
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

/// Four-point star used for the Prompt input sparkles.
struct SparkleShape: Shape {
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
