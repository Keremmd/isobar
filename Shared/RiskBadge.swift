import SwiftUI
import IsobarCore

/// The worst risk in the next 12 hours and when it starts: symbol, word and tint together.
struct RiskBadge: View {
    let level: RiskLevel
    let start: Date?
    var calendar: Calendar = .autoupdatingCurrent
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(level: RiskLevel, start: Date?) {
        self.level = level
        self.start = start
    }

    /// "Moderate risk from 2 PM", or "Low risk". Shown and read aloud.
    nonisolated static func label(level: RiskLevel, start: Date?, calendar: Calendar) -> String {
        let title = String(localized: "\(level.title) risk")
        guard level != .low, let start else { return title }
        return String(localized: "\(title) from \(ClockFormat.string(start, "h a", calendar: calendar))")
    }

    var body: some View {
        let tint = Theme.color(for: level)
        // A capsule while it is one line; a rounded plate once large text wraps it.
        let shape = dynamicTypeSize.isAccessibilitySize
            ? AnyShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            : AnyShape(Capsule())
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: Theme.symbol(for: level))
                .imageScale(.small)
            Text(Self.label(level: level, start: start, calendar: calendar))
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(tint.opacity(0.14), in: shape)
        .overlay(shape.stroke(tint.opacity(0.35), lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(level: level, start: start, calendar: calendar))
    }
}
