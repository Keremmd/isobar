import XCTest
import IsobarCore
@testable import Isobar

final class LegalDocumentTests: XCTestCase {
    func testBlocks() {
        let text = """
        # Privacy

        First line
        continues here.

        ## Location
        - One
        - Two *em*

        Last.
        """
        XCTAssertEqual(LegalMarkdown.blocks(text), [
            .heading(level: 1, text: "Privacy"),
            .paragraph("First line continues here."),
            .heading(level: 2, text: "Location"),
            .bullet("One"),
            .bullet("Two *em*"),
            .paragraph("Last."),
        ])
    }

    func testBothDocumentsAreBundledWithTheApp() throws {
        let privacy = try XCTUnwrap(LegalDocument.privacy.text)
        XCTAssertTrue(privacy.contains("Apple Weather"))
        XCTAssertTrue(privacy.contains("does not collect"))
        let terms = try XCTUnwrap(LegalDocument.terms.text)
        XCTAssertTrue(terms.contains("https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"))
        XCTAssertTrue(terms.contains("Isobar is not a medical device and does not provide medical advice. Talk to a doctor about your headaches."))
    }

    /// The policy and the permission prompt describe the real flows: an approximate (~1 km)
    /// location to Apple Weather and to Apple's Maps services, and typed city searches to Maps.
    func testPrivacyCopyDisclosesEveryLocationFlow() throws {
        let privacy = try XCTUnwrap(LegalDocument.privacy.text)
        XCTAssertTrue(privacy.contains("about 1 km"))
        XCTAssertTrue(privacy.contains("Apple Weather (WeatherKit), to get the pressure forecast"))
        XCTAssertTrue(privacy.contains("Apple's Maps services, to look up the name of your place"))
        XCTAssertTrue(privacy.contains("the text you type is sent to Apple's Maps services"))
        XCTAssertFalse(privacy.contains("only on your iPhone"))

        let usage = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") as? String)
        XCTAssertTrue(usage.contains("approximate location (about 1 km)"))
        XCTAssertTrue(usage.contains("Apple Weather"))
        XCTAssertTrue(usage.contains("Apple Maps"))
    }

    /// Reverse geocoding gets the rounded cell (two decimals, about 1 km), never the raw fix.
    func testReverseGeocodingUsesTheRoundedCell() {
        let cell = LocationCell(latitude: 30.267_153, longitude: -97.743_061)
        let sent = LocationService.geocodingLocation(for: cell)
        XCTAssertEqual(sent.coordinate.latitude, 30.27, accuracy: 1e-9)
        XCTAssertEqual(sent.coordinate.longitude, -97.74, accuracy: 1e-9)
    }
}
