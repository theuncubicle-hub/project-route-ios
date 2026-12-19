import Foundation

/// A clock time someone said, like "12:45", "noon" or "3 pm tomorrow".
public struct SpokenClock: Equatable {
    public enum Day: Equatable {
        case today, tomorrow
        /// Calendar weekday, 1 = Sunday.
        case weekday(Int)
    }

    public var hour: Int
    public var minute: Int
    /// No AM or PM was said, so the sensible one is picked when the date is worked out.
    public var ambiguous: Bool
    public var day: Day?

    public init(hour: Int, minute: Int, ambiguous: Bool = false, day: Day? = nil) {
        self.hour = hour
        self.minute = minute
        self.ambiguous = ambiguous
        self.day = day
    }

    /// The date this means. Without a day it is the next time the clock shows it.
    /// Without AM or PM, early-morning hours (before 6) are never assumed.
    public func date(now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        func at(_ hour: Int, daysAhead: Int) -> Date? {
            calendar.date(byAdding: .day, value: daysAhead, to: today)
                .flatMap { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
        }
        let hours: [Int]
        if ambiguous {
            let base = hour % 12
            hours = base >= 6 ? [base, base + 12] : [base + 12]
        } else {
            hours = [hour]
        }
        switch day {
        case .today:
            return hours.compactMap { at($0, daysAhead: 0) }.first { $0 > now } ?? at(hours[hours.count - 1], daysAhead: 0)
        case .tomorrow:
            return at(hours[0], daysAhead: 1)
        case .weekday(let wanted):
            let ahead = (wanted - calendar.component(.weekday, from: now) + 7) % 7
            if ahead == 0, let later = hours.compactMap({ at($0, daysAhead: 0) }).first(where: { $0 > now }) { return later }
            return at(hours[0], daysAhead: ahead == 0 ? 7 : ahead)
        case nil:
            return hours.compactMap { at($0, daysAhead: 0) }.first { $0 > now } ?? at(hours[0], daysAhead: 1)
        }
    }
}

/// Pulls clock times and stop lengths out of a spoken trip, leaving markers the trip parser understands.
enum SpokenTiming {
    struct Found {
        var text: String
        var arrive: SpokenClock?
        var leave: SpokenClock?
        /// Minutes for every stop, from "2 minutes at each stop".
        var everyStop: Int?
    }

    /// Where "by 12:45" was said. The stop in that clause is where the time applies.
    static let arriveMarker = "\u{1}"
    /// Minutes at a stop, written as marker + digits + marker.
    static let stayMarker = "\u{2}"

    private static let numbers: [String: Int] = [
        "a couple of": 2, "a couple": 2, "couple of": 2, "couple": 2, "a few": 3, "few": 3, "a": 1, "an": 1, "one": 1, "two": 2, "three": 3,
        "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "fifteen": 15,
        "twenty": 20, "thirty": 30, "forty five": 45, "forty-five": 45, "half an": 0,
    ]
    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    /// One clock time: "12:45", "12:45 pm", "3 pm", "noon", or a bare hour that clearly ends the phrase (not "12 Main St").
    private static let clock = #"(?:(\d{1,2}):(\d{2})(?:\s*([ap])\.?m\b\.?)?|(\d{1,2})\s*([ap])\.?m\b\.?|(\d{1,2})(?:\s*o'?clock|(?=\s*(?:$|[,.;]|tomorrow\b|today\b|tonight\b|on\b|and\b|then\b|so\b|because\b)))|(noon|midnight)\b)"#

    static func extract(_ speech: String) -> Found {
        var found = Found(text: speech.replacingOccurrences(of: "\u{2019}", with: "'"))
        // Questions and asides that aren't places.
        for pattern in [
            #"(?:,?\s*\band\b)?\s*\b(?:please\s+)?(?:(?:can|could) you\s+)?(?:tell me|let me know|calculate|figure out|work out)?\s*\b(?:what time|when)\s+(?:do |should |would )?(?:i|we)\s+(?:should |would |need to |have to )*(?:leave|go|head out)\b"#,
            #"\b(?:(?:i|we)\s+(?:need to |have to |will |want to )?)?(?:leave|leaving)\s+(?:from\s+)?(?:my |our |the )?(?:house|home|current location|place)\b(?!\s+(?:at|by|around)\s+\d)"#,
        ] { found.text = replace(pattern, in: found.text) { _ in " , " } }

        // Day words, once for the whole trip.
        var day: SpokenClock.Day?
        found.text = replace(#"\b(tomorrow|today|tonight)(?:\s+(?:morning|afternoon|evening|night))?\b"#, in: found.text) { groups in
            day = groups[1]?.lowercased() == "tomorrow" ? .tomorrow : .today
            return " "
        }
        found.text = replace(#"\b(?:on|this|next)\s+(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b"#, in: found.text) { groups in
            if let name = groups[1]?.lowercased(), let index = weekdays.firstIndex(of: name) { day = .weekday(index + 1) }
            return " "
        }

        // "leave at 11:30" sets the start of the trip.
        found.text = replace(#"(?:\b(?:i|we)(?:'m|'re|'ll)?\s+(?:am |are |will |want to |need to |have to |plan to )?)?\b(?:leave|leaving|head out|heading out|depart|departing)(?:\s+(?:my |our |the )?(?:house|home))?\s+(?:at|by|around)\s+"# + clock, in: found.text) { groups in
            guard let time = read(groups, from: 1) else { return nil }
            found.leave = time
            return " , "
        }
        // "by 12:45" or "at 12:45" anywhere else is when to arrive.
        found.text = replace(#"\b(?:no later than|by|at|before|around)\s+"# + clock, in: found.text) { groups in
            guard let time = read(groups, from: 1) else { return nil }
            found.arrive = time
            return " " + arriveMarker + " "
        }
        found.arrive?.day = day
        found.leave?.day = day

        // "spend a couple minutes", "for 10 minutes", "2 minutes at each stop".
        let amount = #"(\d{1,3}|a couple of|a couple|couple of|couple|a few|few|half an|forty[ -]five|fifteen|twenty|thirty|one|two|three|four|five|six|seven|eight|nine|ten|an|a)"#
        let pattern = #"(?:\b(?:and\s+)?(?:i|we)(?:'ll|\s+will)?\s+(?:probably\s+|only\s+|need to\s+|have to\s+)*)?(?:\b(?:probably\s+)?(?:spend|spending|stay|staying|wait|waiting|takes|take|be there|there|for)\s+)(?:for\s+)?(?:probably\s+|about\s+|around\s+|maybe\s+|like\s+|only\s+|just\s+)*"#
            + amount + #"\s+(minutes?|mins?|hours?|hrs?)\b(?:\s+there)?(\s+(?:at|for)\s+(?:each|every|both|all)\b(?:\s+(?:of\s+)?(?:the\s+)?(?:stops?|places?|one|of them))?)?"#
        found.text = replace(pattern, in: found.text) { groups in
            guard let word = groups[1]?.lowercased(), let unit = groups[2]?.lowercased() else { return nil }
            let hours = unit.hasPrefix("h")
            let minutes: Int
            if word == "half an" {
                minutes = 30
            } else {
                guard let value = Int(word) ?? numbers[word] else { return nil }
                minutes = value * (hours ? 60 : 1)
            }
            guard minutes > 0, minutes <= 24 * 60 else { return nil }
            if groups[3] != nil { found.everyStop = minutes; return " " }
            return " \(stayMarker)\(minutes)\(stayMarker) "
        }
        // "get to", "arrive at" and "be at" all just mean go there; "be there" is the place before it.
        found.text = replace(#"\b(?:get|getting|make it|arrive|be|show up)\s+(?:to|at)\b"#, in: found.text) { _ in "go to" }
        found.text = replace(#"\b(?:(?:i|we)\s+)?(?:(?:need|have|want)\s+to\s+)?(?:get|arrive|be)\s+there\b"#, in: found.text) { _ in " " }
        return found
    }

    private static func read(_ groups: [String?], from first: Int) -> SpokenClock? {
        func number(_ index: Int) -> Int? { groups[first + index].flatMap { Int($0) } }
        if let word = groups[first + 6]?.lowercased() {
            return SpokenClock(hour: word == "noon" ? 12 : 0, minute: 0)
        }
        guard let hour = number(0) ?? number(3) ?? number(5), (0...23).contains(hour) else { return nil }
        let minute = number(1) ?? 0
        guard (0...59).contains(minute) else { return nil }
        if let half = (groups[first + 2] ?? groups[first + 4])?.lowercased() {
            guard (1...12).contains(hour) else { return nil }
            return SpokenClock(hour: hour % 12 + (half == "p" ? 12 : 0), minute: minute)
        }
        return SpokenClock(hour: hour, minute: minute, ambiguous: (1...12).contains(hour))
    }

    /// Replaces each match with what `change` returns, or leaves it alone when that is nil.
    private static func replace(_ pattern: String, in text: String, _ change: ([String?]) -> String?) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }
        let source = text as NSString
        var result = ""
        var position = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let groups = (0..<match.numberOfRanges).map { index -> String? in
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : source.substring(with: range)
            }
            guard let replacement = change(groups) else { continue }
            result += source.substring(with: NSRange(location: position, length: match.range.location - position)) + replacement
            position = match.range.location + match.range.length
        }
        return result + source.substring(from: position)
    }
}
