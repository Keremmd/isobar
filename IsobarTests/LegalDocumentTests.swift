import XCTest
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
}
