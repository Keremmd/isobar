import Foundation
import CoreLocation
import WeatherKit
import IsobarCore
import os

/// Hourly sea-level pressure in hPa for a location cell.
protocol WeatherSource: Sendable {
    func hourlyPressure(cell: LocationCell, from: Date, to: Date) async throws -> [(date: Date, hPa: Double)]
    func currentPressure(cell: LocationCell) async throws -> Double
    /// Current pressure plus hourly `now − 24 h … now + 48 h`, in one request.
    func refreshBundle(cell: LocationCell, now: Date) async throws -> (current: Double, hourly: [(Date, Double)])
    /// True when the last answer was sample data rather than Apple Weather, so Today shows
    /// "Sample data" instead of the Apple Weather attribution.
    var servesSampleData: Bool { get }
}

extension WeatherSource {
    var servesSampleData: Bool { false }
}

enum WeatherSources {
    /// Release always uses WeatherKit. In DEBUG, `-mockWeather` forces the mock; with it,
    /// `-mockScenario calm|moderate|high` picks the shape. DEBUG simulator builds fall back to
    /// the mock when WeatherKit refuses the request (no team ID or WeatherKit capability yet).
    static func makeDefault(arguments: [String] = ProcessInfo.processInfo.arguments) -> any WeatherSource {
        #if DEBUG
        var mock = MockWeatherSource()
        // `-debugNow` stops the mock's clock too.
        if let pinned = DebugLaunch.pinnedNow(arguments: arguments) { mock.now = { pinned } }
        if arguments.contains("-mockWeather") {
            mock.scenario = MockWeatherSource.Scenario(arguments: arguments) ?? .tomorrowNoon
            return mock
        }
        #if targetEnvironment(simulator)
        return FallbackWeatherSource(primary: WeatherKitSource(), fallback: mock)
        #else
        return WeatherKitSource()
        #endif
        #else
        return WeatherKitSource()
        #endif
    }
}

// MARK: - WeatherKit

struct WeatherKitSource: WeatherSource {
    func refreshBundle(cell: LocationCell, now: Date) async throws -> (current: Double, hourly: [(Date, Double)]) {
        let (current, hourly) = try await WeatherService.shared.weather(
            for: cell.location,
            including: .current,
            .hourly(startDate: now.addingTimeInterval(-24 * 3600), endDate: now.addingTimeInterval(48 * 3600)))
        return (current.pressure.hPa, hourly.forecast.map { ($0.date, $0.pressure.hPa) })
    }

    func hourlyPressure(cell: LocationCell, from: Date, to: Date) async throws -> [(date: Date, hPa: Double)] {
        let hourly = try await WeatherService.shared.weather(
            for: cell.location, including: .hourly(startDate: from, endDate: to))
        return hourly.forecast.map { (date: $0.date, hPa: $0.pressure.hPa) }
    }

    func currentPressure(cell: LocationCell) async throws -> Double {
        try await WeatherService.shared.weather(for: cell.location, including: .current).pressure.hPa
    }
}

private extension LocationCell {
    var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
}

private extension Measurement where UnitType == UnitPressure {
    var hPa: Double { converted(to: .hectopascals).value }
}

// MARK: - Mock

/// Deterministic pressure: 1016 hPa, a ±1.5 hPa sine with a 24 h period, and a linear drop
/// whose size and start depend on the scenario (relative to the request's `now`).
struct MockWeatherSource: WeatherSource {
    struct Failure: Error {}

    enum Scenario: String, Sendable, CaseIterable {
        /// 7 hPa over 10 h from tomorrow 12:00 local: a High window beyond the 12 h headline.
        case tomorrowNoon
        /// No drop, only the daily ±1.5 hPa tide: Low risk.
        case calm
        /// 4 hPa over 12 h that began 3 h ago: Moderate risk later today.
        case moderate
        /// 7 hPa over 10 h that began 2 h ago: High risk later today.
        case high

        #if DEBUG
        /// The value after `-mockScenario`; `tomorrowNoon` is the default and has no argument.
        init?(arguments: [String]) {
            guard let i = arguments.firstIndex(of: "-mockScenario"), i + 1 < arguments.count,
                  let scenario = Scenario(rawValue: arguments[i + 1]), scenario != .tomorrowNoon else { return nil }
            self = scenario
        }
        #endif

        var dropAmount: Double {
            switch self {
            case .calm: 0
            case .moderate: 4
            case .tomorrowNoon, .high: 7
            }
        }

        var dropHours: Double { self == .moderate ? 12 : 10 }
    }

    var scenario: Scenario = .tomorrowNoon
    var failing = false
    var calendar: Calendar = .current
    var now: @Sendable () -> Date = { Date() }

    static let baseline = 1016.0
    static let amplitude = 1.5

    var servesSampleData: Bool { true }

    func refreshBundle(cell: LocationCell, now: Date) async throws -> (current: Double, hourly: [(Date, Double)]) {
        if failing { throw Failure() }
        let start = dropStart(now: now)
        let hours = Self.hours(from: now.addingTimeInterval(-24 * 3600), to: now.addingTimeInterval(48 * 3600))
        return (pressure(at: now, dropStart: start), hours.map { ($0, pressure(at: $0, dropStart: start)) })
    }

    func hourlyPressure(cell: LocationCell, from: Date, to: Date) async throws -> [(date: Date, hPa: Double)] {
        if failing { throw Failure() }
        let start = dropStart(now: now())
        return Self.hours(from: from, to: to).map { (date: $0, hPa: pressure(at: $0, dropStart: start)) }
    }

    func currentPressure(cell: LocationCell) async throws -> Double {
        if failing { throw Failure() }
        let t = now()
        return pressure(at: t, dropStart: dropStart(now: t))
    }

    private func dropStart(now: Date) -> Date {
        let hour = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        switch scenario {
        case .moderate: return hour.addingTimeInterval(-3 * 3600)
        case .calm, .high: return hour.addingTimeInterval(-2 * 3600)
        case .tomorrowNoon: break
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    /// The sine peaks on half hours, so hourly samples never reach the 3 hPa/12 h
    /// Moderate threshold on their own; only the drop makes a risk window.
    private func pressure(at t: Date, dropStart: Date) -> Double {
        let phase = (t.timeIntervalSince(dropStart) + 1800) / 86_400
        let sine = Self.amplitude * sin(2 * .pi * phase)
        let progress = min(max(t.timeIntervalSince(dropStart) / (scenario.dropHours * 3600), 0), 1)
        return Self.baseline + sine - scenario.dropAmount * progress
    }

    /// Top-of-hour dates in `from…to`.
    private static func hours(from: Date, to: Date) -> [Date] {
        let first = (from.timeIntervalSince1970 / 3600).rounded(.up) * 3600
        return stride(from: first, through: to.timeIntervalSince1970, by: 3600).map { Date(timeIntervalSince1970: $0) }
    }
}

// MARK: - Fallback

/// Uses `primary`, and `fallback` when `primary` throws an authorization or entitlement error.
struct FallbackWeatherSource: WeatherSource {
    let primary: any WeatherSource
    let fallback: any WeatherSource
    /// Which source answered last.
    private let usedFallback = OSAllocatedUnfairLock(initialState: false)
    private static let log = Logger(subsystem: "com.isobar.app", category: "weather")

    init(primary: any WeatherSource, fallback: any WeatherSource) {
        self.primary = primary
        self.fallback = fallback
    }

    var servesSampleData: Bool {
        usedFallback.withLock { $0 } ? fallback.servesSampleData : primary.servesSampleData
    }

    func refreshBundle(cell: LocationCell, now: Date) async throws -> (current: Double, hourly: [(Date, Double)]) {
        try await attempt { try await $0.refreshBundle(cell: cell, now: now) }
    }

    func hourlyPressure(cell: LocationCell, from: Date, to: Date) async throws -> [(date: Date, hPa: Double)] {
        try await attempt { try await $0.hourlyPressure(cell: cell, from: from, to: to) }
    }

    func currentPressure(cell: LocationCell) async throws -> Double {
        try await attempt { try await $0.currentPressure(cell: cell) }
    }

    private func attempt<T>(_ call: (any WeatherSource) async throws -> T) async throws -> T {
        do {
            let value = try await call(primary)
            usedFallback.withLock { $0 = false }
            return value
        } catch where Self.isAuthorizationError(error) {
            Self.log.notice("WeatherKit unavailable (\(String(describing: error), privacy: .public)); using mock weather")
            let value = try await call(fallback)
            usedFallback.withLock { $0 = true }
            return value
        }
    }

    /// WeatherKit without a team ID or capability throws `WeatherError.permissionDenied`, or an
    /// NSError from the WeatherDaemon JWT authenticator.
    static func isAuthorizationError(_ error: any Error) -> Bool {
        if let weatherError = error as? WeatherError, case .permissionDenied = weatherError { return true }
        var current: NSError? = error as NSError
        while let ns = current {
            let text = "\(ns.domain) \(ns.localizedDescription)".lowercased()
            if ["authenticat", "entitlement", "permission"].contains(where: text.contains) { return true }
            current = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }
}
