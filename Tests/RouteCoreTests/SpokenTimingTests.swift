import XCTest
import RouteCore

final class SpokenTimingTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Denver")!
        return calendar
    }
    /// Friday, December 18, 2026.
    private func day(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testOwnerMovieTrip() {
        let trip = SpokenTrip.parse("I need to pick up Sam at 12 Main St, then pick up Alex at 40 Oak Ave, spend a couple minutes at each stop, and I need to be at the movie theater by 12:45 tomorrow")
        XCTAssertEqual(trip.stops, ["12 Main St", "40 Oak Ave", "the movie theater"])
        XCTAssertEqual(trip.arriveStop, 2)
        XCTAssertEqual(trip.minutes, [0: 2, 1: 2, 2: 2])
        XCTAssertEqual(trip.arrive?.date(now: day(18, 23), calendar: calendar), day(19, 12, 45))
    }

    func testLeavingHomeAndAskingWhenToLeaveAreNotStops() {
        let trip = SpokenTrip.parse("Leave my house, stop at Walmart for 10 minutes, get to the dentist by 3 pm and tell me what time I should leave")
        XCTAssertEqual(trip.stops, ["Walmart", "the dentist"])
        XCTAssertEqual(trip.minutes, [0: 10])
        XCTAssertEqual(trip.arriveStop, 1)
        XCTAssertEqual(trip.arrive, SpokenClock(hour: 15, minute: 0))
    }

    func testBeThereMeansThePlaceBefore() {
        let trip = SpokenTrip.parse("Costco, then the movie theater and be there by 12:45")
        XCTAssertEqual(trip.stops, ["Costco", "the movie theater"])
        XCTAssertEqual(trip.arriveStop, 1)
    }

    func testLeaveAt() {
        let trip = SpokenTrip.parse("I want to leave at 9:30 am and go to Costco and Target")
        XCTAssertEqual(trip.stops, ["Costco", "Target"])
        XCTAssertEqual(trip.leave, SpokenClock(hour: 9, minute: 30))
        XCTAssertNil(trip.arrive)
    }

    func testAddressesAreNotTimes() {
        let trip = SpokenTrip.parse("Stop at 12 Main St and Walmart")
        XCTAssertNil(trip.arrive)
        XCTAssertEqual(trip.stops, ["12 Main St", "Walmart"])
        XCTAssertEqual(SpokenTrip.parse("Go to the bank before Target").rules.count, 1)
    }

    func testPickingTheDate() {
        func date(_ clock: SpokenClock, _ now: Date) -> Date? { clock.date(now: now, calendar: calendar) }
        let quarterTo = SpokenClock(hour: 12, minute: 45, ambiguous: true)
        XCTAssertEqual(date(quarterTo, day(18, 9)), day(18, 12, 45))
        XCTAssertEqual(date(quarterTo, day(18, 14)), day(19, 12, 45))
        let nine = SpokenClock(hour: 9, minute: 0, ambiguous: true)
        XCTAssertEqual(date(nine, day(18, 8)), day(18, 9))
        XCTAssertEqual(date(nine, day(18, 10)), day(18, 21))
        XCTAssertEqual(date(SpokenClock(hour: 3, minute: 0, ambiguous: true), day(18, 1)), day(18, 15))
        XCTAssertEqual(date(SpokenClock(hour: 9, minute: 0, ambiguous: true, day: .weekday(7)), day(18, 10)), day(19, 9))
        XCTAssertEqual(date(SpokenClock(hour: 9, minute: 0, day: .weekday(6)), day(18, 10)), day(25, 9))
    }
}
