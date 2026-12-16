import CoreGraphics
import Foundation

enum WallpaperPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case aurora = "Aurora"
    case plasma = "Plasma"
    case cyberGrid = "Cyber Grid"
    case nebula = "Nebula"
    case ember = "Ember"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .aurora: return "Северное сияние и звёзды"
        case .plasma: return "Плавная неоновая плазма"
        case .cyberGrid: return "Неоновый горизонт и сетка"
        case .nebula: return "Космическая туманность"
        case .ember: return "Тёплые парящие искры"
        }
    }

    var systemIcon: String {
        switch self {
        case .aurora: return "wind"
        case .plasma: return "drop.halffull"
        case .cyberGrid: return "square.grid.3x3.topleft.filled"
        case .nebula: return "sparkles"
        case .ember: return "flame.fill"
        }
    }
}

enum WallpaperPalette: String, CaseIterable, Identifiable, Codable, Sendable {
    case cyberViolet = "Cyber Violet"
    case oceanCyan = "Ocean Cyan"
    case solarGold = "Solar Gold"
    case emeraldGlow = "Emerald"

    var id: String { rawValue }

    var colors: (bgTop: CGColor, bgBottom: CGColor, primary: CGColor, secondary: CGColor, accent: CGColor) {
        switch self {
        case .cyberViolet:
            return (
                rgba(0.04, 0.02, 0.12),
                rgba(0.11, 0.03, 0.22),
                rgba(0.58, 0.22, 1.00),
                rgba(0.15, 0.78, 0.98),
                rgba(1.00, 0.30, 0.72)
            )
        case .oceanCyan:
            return (
                rgba(0.01, 0.05, 0.12),
                rgba(0.02, 0.12, 0.20),
                rgba(0.08, 0.85, 0.92),
                rgba(0.16, 0.45, 1.00),
                rgba(0.45, 1.00, 0.82)
            )
        case .solarGold:
            return (
                rgba(0.08, 0.02, 0.04),
                rgba(0.18, 0.05, 0.04),
                rgba(1.00, 0.48, 0.12),
                rgba(0.95, 0.18, 0.42),
                rgba(1.00, 0.85, 0.32)
            )
        case .emeraldGlow:
            return (
                rgba(0.01, 0.07, 0.06),
                rgba(0.03, 0.15, 0.11),
                rgba(0.10, 0.92, 0.58),
                rgba(0.08, 0.65, 0.88),
                rgba(0.68, 1.00, 0.45)
            )
        }
    }

    private func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
}

struct WallpaperConfig: Equatable, Sendable {
    var preset: WallpaperPreset = .aurora
    var palette: WallpaperPalette = .cyberViolet
    var speed: Double = 1.0
    var intensity: Double = 0.85
}
