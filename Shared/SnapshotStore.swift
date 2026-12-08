import Foundation
import IsobarCore
import os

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
    /// True when the series came from the mock rather than Apple Weather. Optional so
    /// snapshots written before this field decode.
    var isSampleData: Bool?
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
    private static let log = Logger(subsystem: "com.isobar.app", category: "storage")

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func read<T: Decodable>(_ key: String, as type: T.Type = T.self) -> T? {
        lock.lock(); defer { lock.unlock() }
        return readUnlocked(key)
    }

    private func write<T: Encodable>(_ key: String, _ value: T?) {
        lock.lock(); defer { lock.unlock() }
        writeUnlocked(key, value)
    }

    private func readUnlocked<T: Decodable>(_ key: String, as type: T.Type = T.self) -> T? {
        let url = directory.appendingPathComponent("\(key).json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try Self.decoder.decode(T.self, from: try Data(contentsOf: url))
        } catch {
            Self.log.error("Failed to read \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func writeUnlocked<T: Encodable>(_ key: String, _ value: T?) {
        let url = directory.appendingPathComponent("\(key).json")
        guard let value else {
            do { try FileManager.default.removeItem(at: url) } catch let e as CocoaError where e.code == .fileNoSuchFile {
            } catch { Self.log.error("Failed to remove \(key, privacy: .public): \(error.localizedDescription, privacy: .public)") }
            return
        }
        do {
            try Self.encoder.encode(value).write(to: url, options: .atomic)
        } catch {
            Self.log.error("Failed to write \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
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

    /// Every stored value, for an atomic read-modify-write through `update(_:)`.
    struct Fields: Equatable {
        var snapshot: ForecastSnapshot?
        var location: StoredLocation?
        var unit: PressureUnit
        var isPro: Bool
        var alertSettings: AlertSettings
        var scheduledAlerts: [String: Date]
        var budget: CallBudget
        var onboardingDone: Bool
        var headacheKinds: Set<String>
    }

    /// Reads every value, lets `body` change them, and writes back the changed ones,
    /// all under the lock, so concurrent updates in this process never lose a write.
    @discardableResult
    func update<R>(_ body: (inout Fields) throws -> R) rethrows -> R {
        lock.lock(); defer { lock.unlock() }
        let old = Fields(
            snapshot: readUnlocked("snapshot"),
            location: readUnlocked("location"),
            unit: readUnlocked("unit") ?? .inHg,
            isPro: readUnlocked("isPro") ?? false,
            alertSettings: readUnlocked("alertSettings") ?? AlertSettings(),
            scheduledAlerts: readUnlocked("scheduledAlerts") ?? [:],
            budget: readUnlocked("budget") ?? CallBudget(),
            onboardingDone: readUnlocked("onboardingDone") ?? false,
            headacheKinds: readUnlocked("headacheKinds") ?? [])
        var new = old
        let result = try body(&new)
        if new.snapshot != old.snapshot { writeUnlocked("snapshot", new.snapshot) }
        if new.location != old.location { writeUnlocked("location", new.location) }
        if new.unit != old.unit { writeUnlocked("unit", new.unit) }
        if new.isPro != old.isPro { writeUnlocked("isPro", new.isPro) }
        if new.alertSettings != old.alertSettings { writeUnlocked("alertSettings", new.alertSettings) }
        if new.scheduledAlerts != old.scheduledAlerts { writeUnlocked("scheduledAlerts", new.scheduledAlerts) }
        if new.budget != old.budget { writeUnlocked("budget", new.budget) }
        if new.onboardingDone != old.onboardingDone { writeUnlocked("onboardingDone", new.onboardingDone) }
        if new.headacheKinds != old.headacheKinds { writeUnlocked("headacheKinds", new.headacheKinds) }
        return result
    }
}
