import Foundation

public struct PressurePoint: Codable, Equatable, Sendable {
    public var date: Date
    public var hPa: Double
    public var segment: Int

    public init(date: Date, hPa: Double, segment: Int) {
        self.date = date
        self.hPa = hPa
        self.segment = segment
    }
}

public struct LocationCell: Codable, Equatable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    /// Rounds both coordinates to 0.01 degrees.
    public init(latitude: Double, longitude: Double) {
        self.latitude = (latitude * 100).rounded() / 100
        self.longitude = (longitude * 100).rounded() / 100
    }

    /// Great-circle distance in kilometres (haversine).
    public func distanceKm(to other: LocationCell) -> Double {
        let r = 6371.0088
        let lat1 = latitude * .pi / 180
        let lat2 = other.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }
}

public enum Segmenter {
    public static let splitDistanceKm = 25.0

    public static func isNewSegment(from: LocationCell?, to: LocationCell) -> Bool {
        guard let from else { return true }
        return from.distanceKm(to: to) > splitDistanceKm
    }
}
