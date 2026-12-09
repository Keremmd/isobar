import SwiftUI
import IsobarCore

/// What the learner has found so far, in one sentence. Free users see a locked stand-in.
struct InsightsCard: View {
    let result: ThresholdResult?
    let isPro: Bool
    let unit: PressureUnit
    let onUpgrade: () -> Void

    var body: some View {
        if isPro {
            if let result {
                card {
                    Text(HistoryCopy.insight(result, unit: unit))
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if result.matchedLogs > 0 {
                        Text(HistoryCopy.basis(logs: result.matchedLogs))
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } else {
            Button(action: onUpgrade) {
                card {
                    Text("See how your headaches line up with pressure drops")
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Label(String(localized: "Unlock insights with Pro"), systemImage: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "waveform.path.ecg")
                    .accessibilityHidden(true)
                Text("Your pattern")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.secondaryInk)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.surface, in: .rect(cornerRadius: 22))
        .contentShape(Rectangle())
    }
}
