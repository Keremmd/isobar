import XCTest
@testable import IsobarCore

final class DropsTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func point(hour: Int, _ hPa: Double, segment: Int = 0) -> PressurePoint {
        PressurePoint(date: t0.addingTimeInterval(Double(hour) * 3600), hPa: hPa, segment: segment)
    }

    func testFlatSeriesHasNoDrop() {
        let series = (0..<30).map { point(hour: $0, 1013) }
        XCTAssertTrue(DropCalculator.drops(windowHours: 6, in: series).allSatisfy { $0 == 0 })
    }

    func testLinearDrop() {
        let series = (0...12).map { point(hour: $0, 1013 - 0.5 * Double($0)) }
        XCTAssertEqual(DropCalculator.drop(at: 12, windowHours: 12, in: series), 6.0, accuracy: 1e-9)
        XCTAssertEqual(DropCalculator.drop(at: 12, windowHours: 6, in: series), 3.0, accuracy: 1e-9)
        XCTAssertEqual(DropCalculator.drop(at: 12, windowHours: 3, in: series), 1.5, accuracy: 1e-9)
    }

    func testRiseIsNotADrop() {
        let series = (0...12).map { point(hour: $0, 1000 + 0.5 * Double($0)) }
        XCTAssertTrue(DropCalculator.drops(windowHours: 6, in: series).allSatisfy { $0 == 0 })
    }

    func testSegmentBoundaryIsNotCrossed() {
        let series = (0..<6).map { point(hour: $0, 1020, segment: 0) }
            + (6..<12).map { point(hour: $0, 1005, segment: 1) }
        XCTAssertEqual(DropCalculator.drop(at: 8, windowHours: 12, in: series), 0, accuracy: 1e-9)
    }

    func testGapInSeriesUsesTimestamps() {
        let hours = [0, 1, 2, 6, 7]
        let values = [1013.0, 1013, 1013, 1007, 1007]
        let series = zip(hours, values).map { point(hour: $0, $1) }
        XCTAssertEqual(DropCalculator.drop(at: 3, windowHours: 3, in: series), 0, accuracy: 1e-9)
        XCTAssertEqual(DropCalculator.drop(at: 3, windowHours: 6, in: series), 6.0, accuracy: 1e-9)
    }
}
