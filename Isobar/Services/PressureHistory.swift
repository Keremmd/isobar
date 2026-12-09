import Foundation
import SwiftData
import IsobarCore

/// Stored `PressureSample`s: segment assignment, upserts, and series that keep the
/// `DropCalculator` invariants (top-of-hour dates, strictly increasing, one point per hour,
/// contiguous segments).
@MainActor
struct PressureHistory {
    let context: ModelContext

    static func hour(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
    }

    // MARK: Segments

    /// The segment new data for `cell` belongs to: the newest segment, or a new one
    /// (max + 1) when `cell` is a jump from the newest segment's latest cell.
    func segment(for cell: LocationCell) throws -> Int {
        var descriptor = FetchDescriptor<PressureSample>(
            sortBy: [SortDescriptor(\.segment, order: .reverse), SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        guard let latest = try context.fetch(descriptor).first else { return 0 }
        let latestCell = LocationCell(latitude: latest.latitude, longitude: latest.longitude)
        return Segmenter.isNewSegment(from: latestCell, to: cell) ? latest.segment + 1 : latest.segment
    }

    /// The stored sample closest in time to `date`.
    func nearest(to date: Date) throws -> PressureSample? {
        var before = FetchDescriptor<PressureSample>(
            predicate: #Predicate { $0.date <= date }, sortBy: [SortDescriptor(\.date, order: .reverse)])
        before.fetchLimit = 1
        var after = FetchDescriptor<PressureSample>(
            predicate: #Predicate { $0.date > date }, sortBy: [SortDescriptor(\.date)])
        after.fetchLimit = 1
        let candidates = try context.fetch(before) + context.fetch(after)
        return candidates.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    /// Whether a sample for `cell` lies within an hour of `date`'s hour.
    func hasSample(near date: Date, cell: LocationCell) throws -> Bool {
        let hour = Self.hour(date)
        let lo = hour.addingTimeInterval(-3600), hi = hour.addingTimeInterval(3600)
        let lat = cell.latitude, lon = cell.longitude
        var descriptor = FetchDescriptor<PressureSample>(
            predicate: #Predicate { $0.date >= lo && $0.date <= hi && $0.latitude == lat && $0.longitude == lon })
        descriptor.fetchLimit = 1
        return try !context.fetch(descriptor).isEmpty
    }

    func oldestDate() throws -> Date? {
        var descriptor = FetchDescriptor<PressureSample>(sortBy: [SortDescriptor(\.date)])
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.date
    }

    /// Top-of-hour dates in `from…to` that have no sample in any segment.
    func missingHours(from: Date, to: Date) throws -> [Date] {
        let lo = Self.hour(from), hi = Self.hour(to)
        let present = Set(try samples(from: lo, to: hi).map(\.date))
        return stride(from: lo.timeIntervalSince1970, through: hi.timeIntervalSince1970, by: 3600)
            .map { Date(timeIntervalSince1970: $0) }
            .filter { !present.contains($0) }
    }

    // MARK: Writes

    /// Inserts or overwrites (same cell and hour) every point, then removes other cells'
    /// samples of the same segment at those hours, so a segment keeps one sample per hour.
    func upsert(_ points: [(Date, Double)], cell: LocationCell, segment: Int, source: String) throws {
        let incoming = Dictionary(points.map { (Self.hour($0.0), $0.1) }, uniquingKeysWith: { _, newer in newer })
        guard let lo = incoming.keys.min(), let hi = incoming.keys.max() else { return }
        let existing = try samples(from: lo, to: hi)
        var byKey = Dictionary(existing.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })

        for (date, hPa) in incoming {
            let key = PressureSample.makeKey(latitude: cell.latitude, longitude: cell.longitude, date: date)
            if let sample = byKey[key] {
                sample.hPa = hPa
                sample.segment = segment
                sample.source = source
            } else {
                let sample = PressureSample(date: date, hPa: hPa, segment: segment,
                                            latitude: cell.latitude, longitude: cell.longitude, source: source)
                context.insert(sample)
                byKey[key] = sample
            }
        }
        for sample in existing where sample.segment == segment && incoming[sample.date] != nil
            && sample.key != PressureSample.makeKey(latitude: cell.latitude, longitude: cell.longitude, date: sample.date) {
            context.delete(sample)
        }
        try context.save()
    }

    /// Inserts only the points whose hour has no sample yet. Returns the number inserted.
    @discardableResult
    func fillGaps(_ points: [(Date, Double)], cell: LocationCell, segment: Int, source: String) throws -> Int {
        let incoming = Dictionary(points.map { (Self.hour($0.0), $0.1) }, uniquingKeysWith: { _, newer in newer })
        guard let lo = incoming.keys.min(), let hi = incoming.keys.max() else { return 0 }
        let present = Set(try samples(from: lo, to: hi).map(\.date))
        var inserted = 0
        for (date, hPa) in incoming where !present.contains(date) {
            context.insert(PressureSample(date: date, hPa: hPa, segment: segment,
                                          latitude: cell.latitude, longitude: cell.longitude, source: source))
            inserted += 1
        }
        try context.save()
        return inserted
    }

    // MARK: Series

    /// One segment's points in `from…to`.
    func series(segment: Int, from: Date, to: Date) throws -> [PressurePoint] {
        let descriptor = FetchDescriptor<PressureSample>(
            predicate: #Predicate { $0.segment == segment && $0.date >= from && $0.date <= to },
            sortBy: [SortDescriptor(\.date)])
        return Self.normalized(try context.fetch(descriptor))
    }

    /// Every segment's points in `from…to`, for threshold learning. Where segments share an
    /// hour the newest segment wins; segment values are renumbered as runs so each one is
    /// contiguous and no drop is computed across a location change.
    func allSegments(from: Date, to: Date) throws -> [PressurePoint] {
        var runs: [PressurePoint] = []
        var run = -1
        var previousSegment: Int?
        for point in Self.normalized(try samples(from: from, to: to)) {
            if point.segment != previousSegment { run += 1; previousSegment = point.segment }
            runs.append(PressurePoint(date: point.date, hPa: point.hPa, segment: run))
        }
        return runs
    }

    private func samples(from: Date, to: Date) throws -> [PressureSample] {
        try context.fetch(FetchDescriptor<PressureSample>(predicate: #Predicate { $0.date >= from && $0.date <= to }))
    }

    /// One point per top-of-hour date (highest segment wins, then key), sorted by date.
    private static func normalized(_ samples: [PressureSample]) -> [PressurePoint] {
        var best: [Date: PressureSample] = [:]
        for sample in samples {
            let date = hour(sample.date)
            if let current = best[date],
               (current.segment, current.key) >= (sample.segment, sample.key) { continue }
            best[date] = sample
        }
        return best.keys.sorted().map { date in
            let s = best[date]!
            return PressurePoint(date: date, hPa: s.hPa, segment: s.segment)
        }
    }
}
