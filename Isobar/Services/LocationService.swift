import Foundation
import CoreLocation
import MapKit
import Observation
import IsobarCore

/// When-in-use location, reverse geocoding to a "City, ST" name, and city search.
@MainActor @Observable
final class LocationService: NSObject {
    var authorization: CLAuthorizationStatus

    @ObservationIgnored private let manager: CLLocationManager
    @ObservationIgnored private var waiters: [CheckedContinuation<CLLocation?, Never>] = []
    @ObservationIgnored private var authorizationWaiters: [CheckedContinuation<Bool, Never>] = []

    override init() {
        let manager = CLLocationManager()
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        self.manager = manager
        self.authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    func requestWhenInUse() {
        manager.requestWhenInUseAuthorization()
    }

    /// Asks for when-in-use permission if it hasn't been asked yet and waits for the answer.
    /// Returns whether Isobar may use the location.
    func authorize() async -> Bool {
        guard authorization == .notDetermined else { return isAuthorized }
        return await withCheckedContinuation { continuation in
            authorizationWaiters.append(continuation)
            if authorizationWaiters.count == 1 { manager.requestWhenInUseAuthorization() }
        }
    }

    /// One location fix rounded to a cell, with its place name. Nil without permission or a fix.
    /// Only the rounded cell (about 1 km) leaves the device: the raw fix is never geocoded.
    func currentCell() async -> (LocationCell, String)? {
        guard isAuthorized, let location = await requestLocation() else { return nil }
        let cell = LocationCell(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        let name = await placeName(for: cell) ?? String(localized: "Current Location")
        return (cell, name)
    }

    /// What reverse geocoding sends to Apple's Maps services: the cell's rounded centre.
    nonisolated static func geocodingLocation(for cell: LocationCell) -> CLLocation {
        CLLocation(latitude: cell.latitude, longitude: cell.longitude)
    }

    /// Cities and addresses matching `query`, named like "Austin, TX".
    func search(_ query: String) async -> [(name: String, cell: LocationCell)] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        request.resultTypes = .address
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }

        var seen = Set<String>()
        return response.mapItems.compactMap { item in
            let (name, coordinate) = Self.describe(item)
            guard let name, seen.insert(name).inserted else { return nil }
            return (name, LocationCell(latitude: coordinate.latitude, longitude: coordinate.longitude))
        }
    }

    // MARK: Private

    private func requestLocation() async -> CLLocation? {
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
            if waiters.count == 1 { manager.requestLocation() }
        }
    }

    private func finish(_ location: CLLocation?) {
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume(returning: location) }
    }

    private func placeName(for cell: LocationCell) async -> String? {
        let location = Self.geocodingLocation(for: cell)
        if #available(iOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: location),
                  let item = try? await request.mapItems.first else { return nil }
            return Self.describe(item).name
        } else {
            let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
            return placemark.flatMap { Self.join($0.locality, $0.administrativeArea) }
        }
    }

    private static func describe(_ item: MKMapItem) -> (name: String?, coordinate: CLLocationCoordinate2D) {
        if #available(iOS 26, *) {
            let reps = item.addressRepresentations
            return (reps?.cityWithContext(.short) ?? reps?.cityName ?? item.name, item.location.coordinate)
        } else {
            let placemark = item.placemark
            return (join(placemark.locality, placemark.administrativeArea) ?? item.name, placemark.coordinate)
        }
    }

    private static func join(_ locality: String?, _ area: String?) -> String? {
        switch (locality, area) {
        case let (city?, area?): "\(city), \(area)"
        case let (city?, nil): city
        case let (nil, area?): area
        case (nil, nil): nil
        }
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            guard status != .notDetermined else { return }
            let pending = self.authorizationWaiters
            self.authorizationWaiters = []
            pending.forEach { $0.resume(returning: self.isAuthorized) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in self.finish(location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor in self.finish(nil) }
    }
}
