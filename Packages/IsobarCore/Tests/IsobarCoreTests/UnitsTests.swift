import XCTest
@testable import IsobarCore

final class UnitsTests: XCTestCase {
    func testConvertInHg() {
        XCTAssertEqual(PressureUnit.inHg.value(fromHPa: 1013.25), 29.92, accuracy: 0.005)
    }

    func testConvertMmHg() {
        XCTAssertEqual(PressureUnit.mmHg.value(fromHPa: 1013.25), 760.0, accuracy: 0.1)
    }

    func testFormatPerUnit() {
        XCTAssertEqual(PressureUnit.inHg.format(1010.5), "29.84 inHg")
        XCTAssertEqual(PressureUnit.hPa.format(1010.5), "1010.5 hPa")
        XCTAssertEqual(PressureUnit.mb.format(1010.5), "1010.5 mb")
        XCTAssertEqual(PressureUnit.mmHg.format(1010.5), "758 mmHg")
    }

    func testFormatDeltaPerUnit() {
        for sign in [1.0, -1.0] {
            let d = 6.8 * sign
            XCTAssertEqual(PressureUnit.inHg.formatDelta(d), "0.20 inHg")
            XCTAssertEqual(PressureUnit.hPa.formatDelta(d), "6.8 hPa")
            XCTAssertEqual(PressureUnit.mb.formatDelta(d), "6.8 mb")
            XCTAssertEqual(PressureUnit.mmHg.formatDelta(d), "5 mmHg")
        }
    }
}

final class UnitsValueFormatTests: XCTestCase {
    func testFormatValueHasNoUnit() {
        XCTAssertEqual(PressureUnit.inHg.formatValue(1010.5), "29.84")
        XCTAssertEqual(PressureUnit.hPa.formatValue(1010.5), "1010.5")
        XCTAssertEqual(PressureUnit.mmHg.formatValue(1010.5), "758")
    }
}
