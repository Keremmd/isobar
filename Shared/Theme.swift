import SwiftUI
import UIKit
import IsobarCore

/// Isobar's palette and type: a quiet navy instrument face, one brass accent, and calm risk
/// tones that always travel with a word and a symbol.
enum Theme {
    // MARK: Surfaces and ink

    /// Deep navy at night, cool porcelain by day.
    static let background = Color(light: 0xEEF1F4, dark: 0x0B121A)
    /// Raised panels (chart plate, rows).
    static let surface = Color(light: 0xFFFFFF, dark: 0x121B25)
    static let ink = Color(light: 0x0E1620, dark: 0xE8EDF2)
    static let secondaryInk = Color(light: 0x566273, dark: 0x8F9CAB)
    static let hairline = Color(light: 0x0E1620, dark: 0xE8EDF2).opacity(0.1)

    // MARK: Accent

    /// Brass, like an aneroid barometer's bezel. Used for the one thing to do and for "now".
    static let accent = Color(light: 0x84601F, dark: 0xE3C690)
    /// Text and symbols placed on `accent`.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x1B1406)

    // MARK: Risk

    static func color(for level: RiskLevel) -> Color {
        switch level {
        case .low: Color(light: 0x326353, dark: 0x93BBA9)      // sage
        case .moderate: Color(light: 0x834D04, dark: 0xF2A950) // amber
        case .high: Color(light: 0x9C3626, dark: 0xF4846E)     // coral
        }
    }

    /// A different shape per level, so risk never rests on colour alone.
    static func symbol(for level: RiskLevel) -> String {
        switch level {
        case .low: "checkmark.circle.fill"
        case .moderate: "exclamationmark.circle.fill"
        case .high: "exclamationmark.triangle.fill"
        }
    }

    // MARK: Type

    /// The big reading: light, tabular, tightly tracked, like engraved dial numerals.
    static func reading(size: CGFloat) -> Font {
        .system(size: size, weight: .light, design: .default).monospacedDigit()
    }
}

extension Color {
    /// A colour that follows the light/dark appearance, from 0xRRGGBB values.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                  green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255,
                  alpha: 1)
    }
}
