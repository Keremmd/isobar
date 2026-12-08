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
}

enum WeatherSources {
    /// `-mockWeather` forces the mock. DEBUG simulator builds fall back to the mock when
    /// WeatherKit refuses the request (no team ID or WeatherKit capability yet).
    static func makeDefault(arguments: [String] = ProcessInfo.processInfo.arguments) -> any WeatherSource {
        if arguments.contains("-mockWeather") { return MockWeatherSource() }
        #if DEBUG && targetEnvironment(simulator)
        return FallbackWeatherSource(primary: WeatherKitSource(), fallback: MockWeatherSource())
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

/// Deterministic pressure: 1016 hPa, a ±1.5 hPa sine with a 24 h period, and a 7 hPa linear
/// drop over 10 h starting tomorrow 12:00 local (relative to the request's `now`).
struct MockWeatherSource: WeatherSource {
    struct Failure: Error {}

    var failing = false
    var calendar: Calendar = .current
    var now: @Sendable () -> Date = { Date() }

    static let baseline = 1016.0
    static let amplitude = 1.5
    static let dropAmount = 7.0
    static let dropHours = 10.0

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
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    /// The sine peaks on half hours, so hourly samples never reach the 3 hPa/12 h
    /// Moderate threshold on their own; only the drop makes a risk window.
    private func pressure(at t: Date, dropStart: Date) -> Double {
        let phase = (t.timeIntervalSince(dropStart) + 1800) / 86_400
        let sine = Self.amplitude * sin(2 * .pi * phase)
        let progress = min(max(t.timeIntervalSince(dropStart) / (Self.dropHours * 3600), 0), 1)
        return Self.baseline + sine - Self.dropAmount * progress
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
    private static let log = Logger(subsystem: "com.isobar.app", category: "weather")

    func refreshBundle(cell: LocationCell, now: Date) async throws -> (current: Double, hourly: [(Date, Double)]) {
        do { return try await primary.refreshBundle(cell: cell, now: now) } catch where Self.isAuthorizationError(error) {
            Self.useFallback(error)
            return try await fallback.refreshBundle(cell: cell, now: now)
        }
    }

    func hourlyPressure(cell: LocationCell, from: Date, to: Date) async throws -> [(date: Date, hPa: Double)] {
        do { return try await primary.hourlyPressure(cell: cell, from: from, to: to) } catch where Self.isAuthorizationError(error) {
            Self.useFallback(error)
            return try await fallback.hourlyPressure(cell: cell, from: from, to: to)
        }
    }

    func currentPressure(cell: LocationCell) async throws -> Double {
        do { return try await primary.currentPressure(cell: cell) } catch where Self.isAuthorizationError(error) {
            Self.useFallback(error)
            return try await fallback.currentPressure(cell: cell)
        }
    }

    private static func useFallback(_ error: any Error) {
        log.notice("WeatherKit unavailable (\(String(describing: error), privacy: .public)); using mock weather")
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
