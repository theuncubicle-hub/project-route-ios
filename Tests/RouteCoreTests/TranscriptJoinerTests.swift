import XCTest
import RouteCore

final class TranscriptJoinerTests: XCTestCase {
    /// What the owner's recording showed: after each pause the recognizer only reported the new words.
    func testPausesKeepEarlierWords() {
        var joiner = TranscriptJoiner()
        for partial in ["I", "I need", "I need to go to Dunkin", "I need to go to Dunkin' Donuts",
                        "I need to go to Dunkin' Donuts Rocky Mountain classical"] {
            joiner.update(partial)
        }
        joiner.update("Academy")
        joiner.update("Academy Hobby lobby")
        joiner.update("And")
        joiner.update("And UPS")
        XCTAssertEqual(joiner.text, "I need to go to Dunkin' Donuts Rocky Mountain classical Academy Hobby lobby And UPS")
    }

    func testRevisionsReplaceInsteadOfRepeating() {
        var joiner = TranscriptJoiner()
        joiner.update("Eye")
        joiner.update("I need")
        joiner.update("I need to go to Hobby lobby")
        joiner.update("I need to go to Hobby Lobby")
        XCTAssertEqual(joiner.text, "I need to go to Hobby Lobby")
    }

    func testEndedSegmentsAreKept() {
        var joiner = TranscriptJoiner()
        joiner.update("Grab a coffee at Starbucks")
        joiner.endSegment()
        joiner.update("then Hobby Lobby")
        XCTAssertEqual(joiner.text, "Grab a coffee at Starbucks then Hobby Lobby")
        joiner.reset()
        XCTAssertEqual(joiner.text, "")
    }
}
