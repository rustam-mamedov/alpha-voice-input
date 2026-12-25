import SwiftUI

struct BreathingGlow<Content: View>: View {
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

struct FadingGlow<Content: View>: View {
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

struct AuraRim: View {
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
                    .init(color: tail.opacity(0), location: 1),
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
