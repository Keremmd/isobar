import Foundation

enum OnboardingStep: Int, CaseIterable {
    case welcome, kinds, location, alerts, paywall

    /// The page after this one; nil after the paywall, which ends onboarding.
    var next: OnboardingStep? { OnboardingStep(rawValue: rawValue + 1) }
}

/// Where first launch is: the page, and on the location page whether the city search shows.
struct OnboardingState: Equatable {
    enum LocationOutcome { case found, denied, unavailable }

    var step: OnboardingStep = .welcome
    var searchingCity = false
    var locationProblem: String?

    mutating func advance() {
        guard let next = step.next else { return }
        step = next
        searchingCity = false
        locationProblem = nil
    }

    /// "Allow location" answered: a fix moves on; a denial or no fix falls through to the search.
    mutating func locationAnswered(_ outcome: LocationOutcome) {
        switch outcome {
        case .found:
            advance()
        case .denied:
            searchingCity = true
            locationProblem = String(localized: "Location is off for Isobar. Search for a city instead.")
        case .unavailable:
            searchingCity = true
            locationProblem = String(localized: "Couldn't find your location. Search for a city instead.")
        }
    }

    mutating func chooseCityInstead() {
        searchingCity = true
        locationProblem = nil
    }
}

enum OnboardingCopy {
    static let welcomeTitle = String(localized: "Know before the pressure drops")
    static let welcomeBody = String(localized: "Sudden drops in air pressure are a common headache trigger. Isobar watches the forecast and gives you a heads-up.")
    static let kindsTitle = String(localized: "What do you get?")
    static let locationTitle = String(localized: "Your local forecast")
    static let locationBody = String(localized: "Isobar needs your location to read the pressure forecast where you are.")
    static let alertsTitle = String(localized: "Get a heads-up")
    static let alertsBody = String(localized: "We'll send at most two alerts a day, and never during your quiet hours.")

    /// Page 2's names for the log's kinds.
    static func kindTitle(_ kind: String) -> String {
        switch kind {
        case "migraine": String(localized: "Migraine")
        case "sinus": String(localized: "Sinus headache")
        case "tension": String(localized: "Tension headache")
        default: String(localized: "Other")
        }
    }
}

/// URLs the app opens: `isobar://pro` (the widgets' "Unlock with Pro").
enum DeepLink: Equatable {
    case pro

    init?(url: URL) {
        guard url.scheme?.lowercased() == "isobar" else { return nil }
        switch url.host()?.lowercased() {
        case "pro": self = .pro
        default: return nil
        }
    }
}
