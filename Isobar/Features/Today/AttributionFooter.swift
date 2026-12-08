import SwiftUI
import WeatherKit

/// Apple Weather mark and legal link whenever WeatherKit data is shown; "Sample data" for the mock.
struct AttributionFooter: View {
    let isSampleData: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var attribution: WeatherAttribution?

    private static let legalFallback = URL(string: "https://weatherkit.apple.com/legal-attribution.html")!

    var body: some View {
        Group {
            if isSampleData {
                Label("Sample data", systemImage: "flask")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
            } else {
                HStack(spacing: 12) {
                    AsyncImage(url: colorScheme == .dark ? attribution?.combinedMarkDarkURL
                                                          : attribution?.combinedMarkLightURL) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Text(verbatim: "\u{F8FF} Weather").font(.footnote.weight(.semibold))
                    }
                    .frame(height: 12)
                    .accessibilityLabel(attribution?.serviceName ?? "Apple Weather")

                    Link(String(localized: "Legal"), destination: attribution?.legalPageURL ?? Self.legalFallback)
                        .font(.footnote)
                }
                .foregroundStyle(Theme.secondaryInk)
                .task { attribution = try? await WeatherService.shared.attribution }
            }
        }
        .frame(maxWidth: .infinity)
    }
}
