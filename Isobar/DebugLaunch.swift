#if DEBUG
import Foundation
import IsobarCore

/// Launch arguments for simulator screenshots and manual testing. Never compiled into Release.
enum DebugLaunch {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    /// `-seedLocation Austin` stores Austin, TX as a manual location.
    static var seedLocation: StoredLocation? {
        guard let i = arguments.firstIndex(of: "-seedLocation"), i + 1 < arguments.count else { return nil }
        switch arguments[i + 1].lowercased() {
        case "austin": return StoredLocation(cell: LocationCell(latitude: 30.27, longitude: -97.74),
                                             placeName: "Austin, TX", isManual: true)
        default: return nil
        }
    }

    /// `-debugPro` treats the user as subscribed.
    static var forcesPro: Bool { arguments.contains("-debugPro") }

    /// `-mockSensor` shows a fixed barometer reading where there is no sensor (the simulator).
    static var mockSensorHPa: Double? { arguments.contains("-mockSensor") ? 1008.6 : nil }
}
#endif
