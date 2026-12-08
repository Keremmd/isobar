import Foundation

public enum PressureUnit: String, CaseIterable, Codable, Sendable {
    case inHg, hPa, mb, mmHg

    public func value(fromHPa hPa: Double) -> Double {
        switch self {
        case .inHg: hPa * 0.0295299830714
        case .mmHg: hPa * 0.750061683
        case .hPa, .mb: hPa
        }
    }

    private var decimals: Int {
        switch self {
        case .inHg: 2
        case .hPa, .mb: 1
        case .mmHg: 0
        }
    }

    private func number(_ value: Double) -> String {
        String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private func formatted(_ value: Double) -> String {
        "\(number(value)) \(rawValue)"
    }

    /// The value in this unit without the unit symbol, e.g. "29.84".
    public func formatValue(_ hPa: Double) -> String {
        number(value(fromHPa: hPa))
    }

    public func format(_ hPa: Double) -> String {
        formatted(value(fromHPa: hPa))
    }

    public func formatDelta(_ hPa: Double) -> String {
        formatted(abs(value(fromHPa: hPa)))
    }
}
