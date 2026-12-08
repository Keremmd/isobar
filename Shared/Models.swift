import Foundation
import SwiftData
import IsobarCore

@Model
final class HeadacheEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    /// 1 mild, 2 moderate, 3 severe
    var severity: Int = 1
    /// migraine | sinus | tension | other
    var kind: String?
    var note: String = ""
    var cell: LocationCell?

    init(id: UUID = UUID(), date: Date, severity: Int, kind: String? = nil, note: String = "", cell: LocationCell? = nil) {
        self.id = id
        self.date = date
        self.severity = severity
        self.kind = kind
        self.note = note
        self.cell = cell
    }
}

@Model
final class PressureSample {
    /// "\(latitude),\(longitude),\(epochHour)" — one sample per cell and hour.
    @Attribute(.unique) var key: String = ""
    var date: Date = Date()
    var hPa: Double = 0
    var segment: Int = 0
    var latitude: Double = 0
    var longitude: Double = 0
    /// forecast | history
    var source: String = "forecast"

    init(date: Date, hPa: Double, segment: Int, latitude: Double, longitude: Double, source: String) {
        self.key = Self.makeKey(latitude: latitude, longitude: longitude, date: date)
        self.date = date
        self.hPa = hPa
        self.segment = segment
        self.latitude = latitude
        self.longitude = longitude
        self.source = source
    }

    static func makeKey(latitude: Double, longitude: Double, date: Date) -> String {
        "\(latitude),\(longitude),\(Int(date.timeIntervalSince1970 / 3600))"
    }
}

enum SharedModelContainer {
    static func make(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([HeadacheEntry.self, PressureSample.self])
        if inMemory {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        let url = AppGroup.containerURL.appendingPathComponent("Isobar.store")
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
    }
}
