import XCTest
@testable import IsobarCore

final class PressureSeriesTests: XCTestCase {
    func testCellRounding() {
        let cell = LocationCell(latitude: 30.26715, longitude: -97.74306)
        XCTAssertEqual(cell, LocationCell(latitude: 30.27, longitude: -97.74))
    }

    func testSegmentSplit() {
        let austin = LocationCell(latitude: 30.27, longitude: -97.74)
        let roundRock = LocationCell(latitude: 30.51, longitude: -97.68)
        let near = LocationCell(latitude: 30.30, longitude: -97.70)
        XCTAssertEqual(austin.distanceKm(to: roundRock), 27, accuracy: 1.5)
        XCTAssertTrue(Segmenter.isNewSegment(from: austin, to: roundRock))
        XCTAssertFalse(Segmenter.isNewSegment(from: austin, to: near))
        XCTAssertTrue(Segmenter.isNewSegment(from: nil, to: austin))
    }
}
