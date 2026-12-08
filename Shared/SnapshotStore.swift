import Foundation
import IsobarCore

struct ForecastSnapshot: Codable, Equatable, Sendable {
    var fetchedAt: Date
    var cell: LocationCell
    var placeName: String
    /// −7 d … +48 h
    var series: [PressurePoint]
    var currentHPa: Double
    var headline: Headline
    var windows: [RiskWindow]
    var personalThreshold: Double?
}

struct StoredLocation: Codable, Equatable, Sendable {
    var cell: LocationCell
    var placeName: String
    var isManual: Bool
}

/// File-backed JSON store shared between the app and the widget extension.
/// Each key is one JSON file in `directory`; access is serialized by a lock.
final class SnapshotStore: @unchecked Sendable {
    static let shared = SnapshotStore(directory: AppGroup.containerURL.appendingPathComponent("Snapshots", isDirectory: true))

    private let directory: URL
    private let lock = NSLock()

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func read<T: Decodable>(_ key: String, as type: T.Type = T.self) -> T? {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("\(key).json")) else { return nil }
        return try? Self.decoder.decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ key: String, _ value: T?) {
        lock.lock(); defer { lock.unlock() }
        let url = directory.appendingPathComponent("\(key).json")
        guard let value, let data = try? Self.encoder.encode(value) else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? data.write(to: url, options: .atomic)
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    var snapshot: ForecastSnapshot? {
        get { read("snapshot") }
        set { write("snapshot", newValue) }
    }

    var location: StoredLocation? {
        get { read("location") }
        set { write("location", newValue) }
    }

    var unit: PressureUnit {
        get { read("unit") ?? .inHg }
        set { write("unit", newValue) }
    }

    var isPro: Bool {
        get { read("isPro") ?? false }
        set { write("isPro", newValue) }
    }

    var alertSettings: AlertSettings {
        get { read("alertSettings") ?? AlertSettings() }
        set { write("alertSettings", newValue) }
    }

    /// Full alert id -> fire date.
    var scheduledAlerts: [String: Date] {
        get { read("scheduledAlerts") ?? [:] }
        set { write("scheduledAlerts", newValue) }
    }

    var budget: CallBudget {
        get { read("budget") ?? CallBudget() }
        set { write("budget", newValue) }
    }

    var onboardingDone: Bool {
        get { read("onboardingDone") ?? false }
        set { write("onboardingDone", newValue) }
    }

    var headacheKinds: Set<String> {
        get { read("headacheKinds") ?? [] }
        set { write("headacheKinds", newValue) }
    }
}
