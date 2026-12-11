import IsobarCore

/// The one place that says which alert settings are Pro. Free users get High alerts only,
/// the default three-hour lead time and no morning summary.
enum ProGate {
    static let leadHourOptions = [1, 3, 6]
    static let freeLeadHours = AlertSettings().leadHours

    /// Whether choosing this lead time needs Pro.
    static func isLocked(leadHours: Int, isPro: Bool) -> Bool {
        !isPro && leadHours != freeLeadHours
    }

    /// The settings as they apply: the alert tier follows `isPro`, and without Pro the lead
    /// time and morning summary fall back to the free values. Everything else is kept.
    static func clamp(_ settings: AlertSettings, isPro: Bool) -> AlertSettings {
        var settings = settings
        settings.minimum = isPro ? .moderate : .high
        if !isPro {
            settings.leadHours = freeLeadHours
            settings.morningSummaryHour = nil
        }
        return settings
    }
}
