import Foundation

/// What the Settings alerts switch shows. The stored choice counts only while iOS lets Isobar
/// notify: otherwise the switch reads off and a row says why and offers the way to turn it on.
enum AlertsStatus: Equatable {
    case on, off
    /// Notifications were never asked for (onboarding's "Not now").
    case needsPermission
    /// Notifications were refused, or turned off in the Settings app.
    case blocked

    /// `authorization` nil: not read yet, so the stored choice shows.
    init(enabled: Bool, authorization: AlertAuthorization?) {
        switch authorization {
        case .notDetermined?: self = .needsPermission
        case .denied?: self = .blocked
        case .allowed?, nil: self = enabled ? .on : .off
        }
    }

    var switchIsOn: Bool { self == .on }

    struct Prompt: Equatable {
        /// The explanation above the action, if the action does not say it all.
        let message: String?
        let action: String
    }

    /// The inline row under the switch when no alert can arrive.
    var prompt: Prompt? {
        switch self {
        case .on, .off: nil
        case .needsPermission: Prompt(message: nil, action: String(localized: "Turn on alerts"))
        case .blocked: Prompt(message: String(localized: "Notifications are off for Isobar."),
                              action: String(localized: "Open Settings"))
        }
    }
}
