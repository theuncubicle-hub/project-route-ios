import XCTest
import RouteCore

final class SpokenTripTests: XCTestCase {
    func testOwnerExampleKeepsCoffeeBeforeDropOff() {
        let trip = SpokenTrip.parse("I need to go to Dunkin Donuts pick up a coffee, then drop it off to someone at Rocky Mountain Classical and I still have to go to Hobby Lobby and the UPS store")
        XCTAssertEqual(trip.stops, ["Dunkin Donuts", "Rocky Mountain Classical", "Hobby Lobby", "the UPS store"])
        XCTAssertEqual(trip.rules, [SpokenTrip.Rule(first: 0, then: 1)])
    }

    func testPickupAndDropOffWithoutThen() {
        let trip = SpokenTrip.parse("Pick up a cake at Safeway and bring it to the church")
        XCTAssertEqual(trip.stops, ["Safeway", "the church"])
        XCTAssertEqual(trip.rules, [SpokenTrip.Rule(first: 0, then: 1)])
    }

    func testBeforeAndAfter() {
        XCTAssertEqual(SpokenTrip.parse("Go to the bank before Target").rules, [SpokenTrip.Rule(first: 0, then: 1)])
        XCTAssertEqual(SpokenTrip.parse("Costco after the post office").rules, [SpokenTrip.Rule(first: 1, then: 0)])
    }

    func testPlainListHasNoRules() {
        let trip = SpokenTrip.parse("Walmart, Home Depot and Costco")
        XCTAssertEqual(trip.stops, ["Walmart", "Home Depot", "Costco"])
        XCTAssertTrue(trip.rules.isEmpty)
    }

    func testAddressesSurvive() {
        XCTAssertEqual(SpokenTrip.parse("Stop at 12 Main St").stops, ["12 Main St"])
        XCTAssertTrue(SpokenTrip.parse("   ").stops.isEmpty)
    }

    func testStillNeedAddsStopsWithoutOrder() {
        let trip = SpokenTrip.parse("Grab a coffee at Starbucks and drop it off at City Hall, then I still need Walmart and Costco.")
        XCTAssertEqual(trip.stops, ["Starbucks", "City Hall", "Walmart", "Costco"])
        XCTAssertEqual(trip.rules, [SpokenTrip.Rule(first: 0, then: 1)])
    }
}
