import XCTest
@testable import Isobar

final class OnboardingTests: XCTestCase {
    func testStepsRunInOrderThenFinish() {
        var state = OnboardingState()
        var seen = [state.step]
        while let next = state.step.next {
            state.advance()
            XCTAssertEqual(state.step, next)
            seen.append(state.step)
        }
        XCTAssertEqual(seen, [.welcome, .kinds, .location, .alerts, .paywall])
        XCTAssertEqual(OnboardingStep.allCases.count, 5)
    }

    func testLocationFoundMovesOnToAlerts() {
        var state = OnboardingState(step: .location)
        state.locationAnswered(.found)
        XCTAssertEqual(state.step, .alerts)
        XCTAssertFalse(state.searchingCity)
        XCTAssertNil(state.locationProblem)
    }

    func testDeniedOrNoFixFallsThroughToCitySearch() {
        var denied = OnboardingState(step: .location)
        denied.locationAnswered(.denied)
        XCTAssertEqual(denied.step, .location)
        XCTAssertTrue(denied.searchingCity)
        XCTAssertNotNil(denied.locationProblem)

        var noFix = OnboardingState(step: .location)
        noFix.locationAnswered(.unavailable)
        XCTAssertEqual(noFix.step, .location)
        XCTAssertTrue(noFix.searchingCity)
        XCTAssertNotNil(noFix.locationProblem)
    }

    func testAdvancingClearsTheCitySearch() {
        var state = OnboardingState(step: .location)
        state.chooseCityInstead()
        XCTAssertTrue(state.searchingCity)
        XCTAssertNil(state.locationProblem)
        state.advance()
        XCTAssertEqual(state.step, .alerts)
        XCTAssertFalse(state.searchingCity)
    }

    func testKindTitlesOnPageTwo() {
        XCTAssertEqual(HistoryCopy.kinds.map(OnboardingCopy.kindTitle),
                       ["Migraine", "Sinus headache", "Tension headache", "Other"])
    }

    func testFirstChosenKindPreselectsTheLogChip() {
        XCTAssertEqual(HistoryCopy.defaultKind(from: ["tension", "sinus"]), "sinus")
        XCTAssertEqual(HistoryCopy.defaultKind(from: ["other"]), "other")
        XCTAssertNil(HistoryCopy.defaultKind(from: []))
        XCTAssertNil(HistoryCopy.defaultKind(from: ["unknown"]))
    }

    func testProDeepLink() {
        XCTAssertEqual(DeepLink(url: URL(string: "isobar://pro")!), .pro)
        XCTAssertEqual(DeepLink(url: URL(string: "ISOBAR://PRO")!), .pro)
        XCTAssertNil(DeepLink(url: URL(string: "isobar://today")!))
        XCTAssertNil(DeepLink(url: URL(string: "https://pro")!))
    }
}
