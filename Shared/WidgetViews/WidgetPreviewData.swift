import Foundation
import IsobarCore

extension PressureEntry {
    /// A made-up forecast with a Moderate drop three hours out, for the widget gallery's
    /// placeholder and the redacted preview behind "Unlock with Pro".
    static func sample(date: Date, isPro: Bool) -> PressureEntry {
        let hour = (date.timeIntervalSince1970 / 3600).rounded(.down) * 3600
        let series = (-12...48).map { h in
            let f = min(max(Double(h - 3) / 6, 0), 1)
            return PressurePoint(date: Date(timeIntervalSince1970: hour + Double(h) * 3600), hPa: 1016 - 4 * f, segment: 0)
        }
        let start = Date(timeIntervalSince1970: hour)
        let classifier = RiskClassifier(personalThreshold: nil)
        let snapshot = ForecastSnapshot(
            fetchedAt: start, cell: LocationCell(latitude: 0, longitude: 0), placeName: String(localized: "Your location"),
            series: series, currentHPa: 1016,
            headline: HeadlineRisk.compute(series: series, classifier: classifier, now: start),
            windows: RiskWindows.find(series: series, levels: classifier.levels(for: series)),
            personalThreshold: nil, isSampleData: true)
        return WidgetTimeline.build(snapshot: snapshot, isPro: isPro, unit: .inHg, now: date).entries[0]
    }
}
