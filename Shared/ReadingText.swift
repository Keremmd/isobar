import IsobarCore

// How a reading is said and drawn beyond its number, shared by Today and the widgets.

extension PressureUnit {
    /// The unit as VoiceOver should say it.
    var spokenName: String {
        switch self {
        case .inHg: String(localized: "inches")
        case .hPa: String(localized: "hectopascals")
        case .mb: String(localized: "millibars")
        case .mmHg: String(localized: "millimeters of mercury")
        }
    }
}

extension PressureTrend {
    /// The arrow beside the reading on Today and on the widgets.
    var symbolName: String {
        switch self {
        case .rising: "arrow.up.right"
        case .steady: "arrow.right"
        case .falling: "arrow.down.right"
        }
    }
}
