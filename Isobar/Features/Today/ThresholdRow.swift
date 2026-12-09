import SwiftUI
import IsobarCore

/// The personal threshold Pro learns from logged headaches; a blurred value for free users.
struct ThresholdRow: View {
    let threshold: Double?
    let isPro: Bool
    let loggedCount: Int
    let unit: PressureUnit
    let onUpgrade: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if isPro {
            row(note: Text(threshold == nil ? learningNote : String(localized: "A drop this size in 12 hours counts as High for you"))
                    .foregroundStyle(Theme.secondaryInk)) {
                if let threshold { valueText(threshold) }
            }
            .accessibilityElement(children: .combine)
        } else {
            Button(action: onUpgrade) {
                row(note: Text("\(Image(systemName: "lock.fill")) Unlock your personal threshold")
                        .foregroundStyle(Theme.accent)
                        .fontWeight(.semibold)) {
                    // A blurred stand-in drawn as shapes, not as blurred digits: blurred text
                    // is still text, and it fails contrast for anyone who tries to read it.
                    valueText(4.4)
                        .hidden()
                        .overlay {
                            HStack(spacing: 6) {
                                Capsule().frame(maxWidth: .infinity)
                                Capsule().frame(width: 30)
                            }
                            .frame(height: 9)
                            .foregroundStyle(Theme.secondaryInk.opacity(0.6))
                            .blur(radius: 3)
                        }
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Your threshold. Unlock your personal threshold with Isobar Pro"))
        }
    }

    private var learningNote: String {
        loggedCount < ThresholdLearner.minLogs
            ? String(localized: "Log \(ThresholdLearner.minLogs - loggedCount) more headaches and Isobar learns the drop that matters to you")
            : String(localized: "Still learning from your logs. Keep logging headaches.")
    }

    private func valueText(_ hPa: Double) -> some View {
        Text(verbatim: "\(unit.formatDelta(hPa)) / 12 h")
            .font(.body.monospacedDigit().weight(.medium))
            .foregroundStyle(Theme.ink)
    }

    @ViewBuilder
    private func row(note: Text, @ViewBuilder value: () -> some View) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                labels(note)
                value()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                labels(note)
                    .frame(maxWidth: .infinity, alignment: .leading)
                value()
                    .fixedSize()
            }
        }
    }

    private func labels(_ note: Text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Your threshold")
                .font(.body)
                .foregroundStyle(Theme.ink)
            note
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
