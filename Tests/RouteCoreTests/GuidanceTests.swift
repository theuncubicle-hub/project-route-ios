import XCTest
import RouteCore

final class GuidanceTests: XCTestCase {
    /// About 1 km north, then 1 km east, downtown Colorado Springs.
    private let path = RoadPath([RoadPoint(38.8300, -104.8200), RoadPoint(38.8390, -104.8200), RoadPoint(38.8390, -104.8085)])

    func testMatchFollowsTheRoad() throws {
        XCTAssertEqual(path.length, 1999, accuracy: 15)
        let match = try XCTUnwrap(path.match(RoadPoint(38.8345, -104.8198)))
        XCTAssertEqual(match.along, 501, accuracy: 5)
        XCTAssertEqual(match.offset, 17, accuracy: 3)
        XCTAssertEqual(match.heading, 0, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(path.match(RoadPoint(38.8390, -104.8100))).heading, 90, accuracy: 1)
    }

    func testOutAndBackStaysOnTheRightLeg() throws {
        let there = RoadPoint(38.8300, -104.8200), far = RoadPoint(38.8480, -104.8200)
        let loop = RoadPath([there, far, there])
        let car = RoadPoint(38.8390, -104.8200)
        XCTAssertEqual(try XCTUnwrap(loop.match(car, last: 950)).along, 1002, accuracy: 5)
        XCTAssertEqual(try XCTUnwrap(loop.match(car, last: 2950)).along, 3006, accuracy: 10)
    }

    func testRestStartsAtTheCar() throws {
        let rest = path.rest(from: 500)
        XCTAssertEqual(rest.count, 3)
        XCTAssertEqual(rest[0].latitude, 38.8345, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(path.spot(at: 1500)).heading, 90, accuracy: 1)
    }

    /// Apple Maps' real answer for City Hall to the north side: a step ends at its turn.
    private let steps: [(distance: Double, instruction: String)] = [
        (0, ""), (16, "Turn right onto N Nevada Ave"), (321, "Turn left onto E Bijou St"), (729, "Turn right to merge onto I-25 North"),
        (13071, "Take exit 150 onto N Academy Blvd"), (562, "Turn right onto N Academy Blvd toward Voyager Parkway North"),
        (412, "Arrive at the destination"),
    ]

    func testTurnsSitAtTheEndOfTheirStep() {
        let turns = Maneuver.list(steps, length: 15111)
        XCTAssertEqual(turns.map { Int($0.at.rounded()) }, [16, 337, 1066, 14137, 14699, 15111])
        XCTAssertEqual(turns.map(\.kind), [.right, .left, .right, .exit, .right, .arrive])
        XCTAssertEqual(turns.map(\.road), ["N Nevada Ave", "E Bijou St", "I-25 North", "N Academy Blvd", "N Academy Blvd", nil])
        XCTAssertEqual(Maneuver(at: 0, instruction: "At the roundabout, turn right onto New Center Pt").kind, .roundabout)
        XCTAssertEqual(Maneuver(at: 0, instruction: "Keep right onto N Powers Blvd").kind, .slightRight)
        XCTAssertEqual(Maneuver(at: 0, instruction: "Make a U-turn").kind, .uTurn)
    }

    func testWhatIsSaidOnTheWay() {
        let turns = Maneuver.list(steps, length: 15111)
        var voice = Announcer()
        var said: [String] = []
        var along = 20.0
        while along < 15111 {
            let speed = along > 1066 && along < 14137 ? 30.0 : 13.0
            if let words = voice.next(turns, along: along, speed: speed, stop: "Library") { said.append(words) }
            along += speed
        }
        XCTAssertEqual(said, [
            "In a quarter mile, turn left onto East Bijou Street.",
            "In 700 feet, turn left onto East Bijou Street.",
            "Turn left onto East Bijou Street.",
            "In half a mile, turn right to merge onto I 25 North.",
            "In 800 feet, turn right to merge onto I 25 North.",
            "Turn right to merge onto I 25 North.",
            "Continue for 8 miles.",
            "In 1 mile, take exit 150 onto North Academy Boulevard.",
            "In a quarter mile, take exit 150 onto North Academy Boulevard.",
            "Take exit 150 onto North Academy Boulevard.",
            "In a quarter mile, turn right onto North Academy Boulevard toward Voyager Parkway North.",
            "In 800 feet, turn right onto North Academy Boulevard toward Voyager Parkway North.",
            "Turn right onto North Academy Boulevard toward Voyager Parkway North.",
            "In a quarter mile, arrive at Library.",
            "In 700 feet, arrive at Library.",
            "Arrive at Library.",
        ])
    }

    func testTwoQuickTurnsAreSaidTogether() {
        let turns = [Maneuver(at: 500, instruction: "Turn right onto Platte Ave"), Maneuver(at: 580, instruction: "Turn left onto Wahsatch Ave")]
        var voice = Announcer()
        XCTAssertEqual(voice.next(turns, along: 470, speed: 10, stop: "Library"), "Turn right onto Platte Avenue, then turn left onto Wahsatch Avenue.")
    }

    func testRoadNames() {
        XCTAssertEqual(Speakable.text("Turn left onto E St Vrain St"), "Turn left onto East Saint Vrain Street")
        XCTAssertEqual(Speakable.text("Merge onto CO-21 S"), "Merge onto Highway 21 South")
        XCTAssertEqual(Speakable.text("Turn right on Dr Martin Luther King Jr Blvd"), "Turn right on Doctor Martin Luther King Jr Boulevard")
    }

    func testDistances() {
        XCTAssertEqual(DriveDistance.shown(122), "400 ft")
        XCTAssertEqual(DriveDistance.shown(8), "30 ft")
        XCTAssertEqual(DriveDistance.shown(966), "0.6 mi")
        XCTAssertEqual(DriveDistance.shown(20000), "12 mi")
        XCTAssertEqual(DriveDistance.spoken(805), "half a mile")
        XCTAssertEqual(DriveDistance.spoken(1609), "1 mile")
    }

    func testOffRouteNeedsMoreThanOneBadFix() {
        var check = OffRoute()
        XCTAssertFalse(check.check(offset: 80, accuracy: 10, speed: 12))
        XCTAssertFalse(check.check(offset: 10, accuracy: 10, speed: 12))
        for _ in 0..<3 { XCTAssertFalse(check.check(offset: 80, accuracy: 10, speed: 12)) }
        XCTAssertTrue(check.check(offset: 80, accuracy: 10, speed: 12))
        for _ in 0..<10 { XCTAssertFalse(check.check(offset: 80, accuracy: 10, speed: 0.5), "parked beside the road") }
    }
}
