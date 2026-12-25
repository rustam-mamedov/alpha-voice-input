import SwiftUI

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

struct AuraPalette {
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

extension Color {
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
func rotation(_ time: TimeInterval, period: Double) -> Angle {
    .degrees((time / period).truncatingRemainder(dividingBy: 1) * 360)
}

/// A 0...1 sine wave with the given period.
func wave(_ time: TimeInterval, period: Double, offset: Double = 0) -> Double {
    let cycle = ((time + offset) / period).truncatingRemainder(dividingBy: 1)
    return (sin(cycle * 2 * .pi) + 1) / 2
}
