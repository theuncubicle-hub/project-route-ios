import XCTest
import RouteCore

final class SpokenTripTests: XCTestCase {
    func testOwnerExampleKeepsCoffeeBeforeDropOff() {
        let trip = SpokenTrip.parse("I need to go to Dunkin Donuts pick up a coffee, then drop it off to someone at Rocky Mountain Classical and I still have to go to Hobby Lobby and the UPS store")
        XCTAssertEqual(trip.stops, ["Dunkin Donuts", "Rocky Mountain Classical", "Hobby Lobby", "the UPS store"])
        XCTAssertEqual(trip.rules, [SpokenTrip.Rule(first: 0, then: 1, backToBack: true)])
    }

    func testPickupAndDropOffWithoutThen() {
        let trip = SpokenTrip.parse("Pick up a cake at Safeway and bring it to the church")
        XCTAssertEqual(trip.stops, ["Safeway", "the church"])
        XCTAssertEqual(trip.rules, [SpokenTrip.Rule(first: 0, then: 1, backToBack: true)])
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
        XCTAssertEqual(trip.rules, [SpokenTrip.Rule(first: 0, then: 1, backToBack: true)])
    }

    /// The owner's real wording, with no pickup words and a coffee shop instead of a brand.
    func testCoffeeForSomeoneIsLinked() {
        let trip = SpokenTrip.parse("Grab a coffee and drop it off at Rocky Mountain Classical, and I still need Hobby Lobby and UPS")
        XCTAssertEqual(trip.stops.first?.lowercased(), "coffee")
        XCTAssertEqual(trip.rules, [SpokenTrip.Rule(first: 0, then: 1, backToBack: true)])
    }

    /// The owner's 17.1 trip: "then" between two places means go straight there.
    func testThenMeansStraightThere() {
        let trip = SpokenTrip.parse("I need to go to Dunkin' then Rocky Mountain Classical and Hobby Lobby and the UPS store")
        XCTAssertEqual(trip.stops.count, 4)
        XCTAssertEqual(trip.rules, [SpokenTrip.Rule(first: 0, then: 1, backToBack: true)])
    }

    /// The owner's 23.1 trip: a plain list must not tie any two stops together.
    func testListWithArrivalTimeSetsNoOrder() {
        let speech = "Rocky Mountain Classical Academy, Starbucks, Kingpin bowling alley and the AMC movie theater by 12:45"
        let trip = SpokenTrip.parse(speech)
        XCTAssertEqual(trip.stops.count, 4)
        XCTAssertTrue(trip.rules.isEmpty)
        XCTAssertEqual(trip.arriveStop, 3)
        XCTAssertFalse(SpokenTrip.saysOrder(speech))
        XCTAssertTrue(SpokenTrip.saysOrder("Starbucks, then Target"))
    }

    func testFinalStopIsHeard() {
        for speech in ["Starbucks, Kingpin, and end at AMC", "Starbucks, Kingpin, my last stop is AMC", "Starbucks, Kingpin, and finally AMC",
                       "Starbucks, Kingpin and I want to finish up at AMC"] {
            let trip = SpokenTrip.parse(speech)
            XCTAssertEqual(trip.stops, ["Starbucks", "Kingpin", "AMC"], speech)
            XCTAssertEqual(trip.finalStop, 2, speech)
        }
        XCTAssertNil(SpokenTrip.parse("Starbucks and Lands' End").finalStop)
    }

    /// The owner's exact words on 23.1. "Then finish at" must not tie the bowling alley to the movies.
    func testThenFinishAtOnlySetsTheFinalStop() {
        let spoken = "I need to go to Kingpin bowling alley Rocky Mountain classical Academy and then finish at AMC movie theater by 12:45 PM"
        let runTogether = SpokenTrip.parse(spoken)
        XCTAssertEqual(runTogether.stops.last, "AMC movie theater")
        XCTAssertEqual(runTogether.finalStop, runTogether.stops.count - 1)
        XCTAssertEqual(runTogether.arriveStop, runTogether.finalStop)
        XCTAssertTrue(runTogether.rules.isEmpty)
        XCTAssertFalse(SpokenTrip.saysDelivery(spoken))

        let listed = SpokenTrip.parse("Kingpin bowling alley, Rocky Mountain Classical Academy and then finish at AMC movie theater by 12:45 PM")
        XCTAssertEqual(listed.stops.count, 3)
        XCTAssertEqual(listed.finalStop, 2)
        XCTAssertTrue(listed.rules.isEmpty)
    }

    func testThenAfterAListComesAfterAllOfIt() {
        let trip = SpokenTrip.parse("Starbucks, Kingpin and then AMC")
        XCTAssertEqual(trip.stops, ["Starbucks", "Kingpin", "AMC"])
        XCTAssertEqual(trip.rules, [SpokenTrip.Rule(first: 0, then: 2), SpokenTrip.Rule(first: 1, then: 2)])
    }
}
