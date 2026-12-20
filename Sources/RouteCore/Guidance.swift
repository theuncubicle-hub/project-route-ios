import Foundation

/// One turn, and how far along the route it is.
public struct Maneuver: Equatable {
    public enum Kind: Equatable { case left, right, slightLeft, slightRight, uTurn, roundabout, merge, exit, straight, arrive }

    /// Meters from the start of the route to the turn.
    public let at: Double
    public let instruction: String
    public let kind: Kind
    /// The road it leads to, when the instruction names one.
    public let road: String?

    public init(at: Double, instruction: String) {
        self.at = at
        self.instruction = instruction
        kind = Self.kind(of: instruction)
        road = Self.road(in: instruction)
    }

    /// Apple Maps' steps: each is the drive up to its turn, so a turn is at the end of its own step.
    public static func list(_ steps: [(distance: Double, instruction: String)], length: Double) -> [Maneuver] {
        let total = steps.reduce(0) { $0 + $1.distance }
        let scale = total > 0 && length > 0 ? length / total : 1
        var at = 0.0
        return steps.compactMap { step in
            at += step.distance * scale
            let text = step.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : Maneuver(at: min(at, length), instruction: text)
        }
    }

    private static func kind(of text: String) -> Kind {
        let text = text.lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        if has("arrive", "destination") { return .arrive }
        if has("u-turn", "u turn") { return .uTurn }
        if has("roundabout", "traffic circle", "rotary") { return .roundabout }
        if has("exit") { return .exit }
        if has("merge") && !has("turn left", "turn right") { return .merge }
        if has("keep left", "slight left", "bear left") { return .slightLeft }
        if has("keep right", "slight right", "bear right") { return .slightRight }
        if has("left") { return .left }
        if has("right") { return .right }
        return .straight
    }

    private static func road(in text: String) -> String? {
        guard let range = text.range(of: " onto ", options: [.caseInsensitive, .backwards])
            ?? text.range(of: " on ", options: .caseInsensitive) else { return nil }
        var name = String(text[range.upperBound...])
        if let toward = name.range(of: " toward", options: .caseInsensitive) { name = String(name[..<toward.lowerBound]) }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }
}

/// Distances the way a driver reads and hears them.
public enum DriveDistance {
    private static let feet = 3.28084

    /// "400 ft", "0.6 mi", "12 mi"
    public static func shown(_ meters: Double) -> String {
        let ft = max(meters, 0) * feet
        if ft < 1000 {
            let step = ft < 100 ? 10.0 : 50.0
            return "\(Int((ft / step).rounded() * step)) ft"
        }
        let miles = ft / 5280
        return miles < 9.95 ? String(format: "%.1f mi", miles) : "\(Int(miles.rounded())) mi"
    }

    /// "400 feet", "half a mile", "2 miles"
    public static func spoken(_ meters: Double) -> String {
        let ft = max(meters, 0) * feet
        if ft < 1000 { return "\(max(Int((ft / 100).rounded()) * 100, 100)) feet" }
        let quarters = Int((ft / 5280 * 4).rounded())
        switch quarters {
        case ...1: return "a quarter mile"
        case 2: return "half a mile"
        case 3: return "three quarters of a mile"
        case 4, 5: return "1 mile"
        case 6, 7: return "one and a half miles"
        default: return "\(Int((ft / 5280).rounded())) miles"
        }
    }
}

/// Decides what to say and when. Each turn gets an early notice, a closer one, and "now".
public struct Announcer {
    private enum Stage: Int { case none, far, near, now }
    private var turn = -1
    private var said = Stage.none
    /// Meters left when this turn was last mentioned.
    private var saidAt = Double.infinity

    public init() {}

    /// Carry on with a turn already being announced, after the route was refreshed.
    public mutating func resume(at index: Int) { turn = index }

    /// `along` is meters down the route and `speed` meters per second. Returns what to say, if anything.
    public mutating func next(_ turns: [Maneuver], along: Double, speed: Double, stop: String) -> String? {
        guard let index = turns.firstIndex(where: { $0.at > along }) else { return nil }
        let new = index != turn
        if new {
            turn = index
            said = .none
            saidAt = .infinity
        }
        let step = turns[index]
        let left = step.at - along
        let pace = max(speed, 4)
        let stage: Stage
        if left <= max(pace * 5, 35) {
            stage = .now
        } else if left <= max(pace * 18, 160) {
            stage = .near
        } else if left <= (pace > 22 ? 1700 : 850) {
            stage = .far
        } else {
            return new ? "Continue for \(DriveDistance.spoken(left))." : nil
        }
        guard stage.rawValue > said.rawValue else { return nil }
        said = stage
        // Two notices a few seconds apart are only chatter.
        if stage == .near, saidAt - left < max(pace * 20, 200) { return nil }
        saidAt = left
        let words = Self.words(step, stop: stop)
        if stage == .now {
            if step.kind == .arrive { return stop + " is just ahead." }
            if turns.indices.contains(index + 1), turns[index + 1].at - step.at < 160 {
                return Self.capitalized(words) + ", then " + Self.words(turns[index + 1], stop: stop) + "."
            }
            return Self.capitalized(words) + "."
        }
        return "In \(DriveDistance.spoken(left)), \(words)."
    }

    private static func words(_ step: Maneuver, stop: String) -> String {
        if step.kind == .arrive { return "arrive at " + stop }
        let text = Speakable.text(step.instruction)
        return text.prefix(1).lowercased() + text.dropFirst()
    }

    private static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
}

/// Road names as they are said: "N Nevada Ave" is "North Nevada Avenue".
public enum Speakable {
    private static let words = [
        "n": "North", "s": "South", "e": "East", "w": "West", "ne": "Northeast", "nw": "Northwest", "se": "Southeast", "sw": "Southwest",
        "ave": "Avenue", "blvd": "Boulevard", "cir": "Circle", "ct": "Court", "dr": "Drive", "expy": "Expressway", "fwy": "Freeway",
        "hwy": "Highway", "ln": "Lane", "pkwy": "Parkway", "pl": "Place", "pt": "Point", "rd": "Road", "sq": "Square", "ter": "Terrace",
        "trl": "Trail", "mt": "Mount", "hts": "Heights", "vw": "View", "xing": "Crossing", "plz": "Plaza", "brg": "Bridge",
    ]

    public static func text(_ text: String) -> String {
        let parts = text.split(separator: " ").map(String.init)
        return parts.enumerated().map { index, part in
            let trail = part.last.map { ",.;".contains($0) } == true ? String(part.last!) : ""
            let core = trail.isEmpty ? part : String(part.dropLast())
            let key = core.lowercased()
            // "St Vrain" is a saint; "Bijou St" is a street.
            if key == "st" {
                let next = parts.indices.contains(index + 1) ? parts[index + 1] : ""
                let saint = trail.isEmpty && next.first?.isUppercase == true && (index == 0 || parts[index - 1].first?.isLowercase == true || parts[index - 1].count <= 2)
                return (saint ? "Saint" : "Street") + trail
            }
            // "Dr Martin" is a doctor; "Barraport Dr" is a drive.
            if key == "dr", parts.indices.contains(index + 1), parts[index + 1].first?.isUppercase == true,
               index > 0, parts[index - 1].first?.isLowercase == true { return "Doctor" }
            // Only whole capitalized abbreviations, never ordinary words.
            if core.first?.isUppercase == true, let word = words[key] { return word + trail }
            // "I-25" and "CO-21"
            if let dash = core.firstIndex(of: "-"), core[..<dash].allSatisfy(\.isUppercase), !core[..<dash].isEmpty,
               core[core.index(after: dash)...].first?.isNumber == true {
                let route = core[..<dash] == "I" ? "I" : core[..<dash] == "US" ? "U.S." : "Highway"
                return route + " " + core[core.index(after: dash)...] + trail
            }
            return part
        }.joined(separator: " ")
    }
}

/// Notices when the car has really left the route, not just a poor GPS fix.
public struct OffRoute {
    private var misses = 0
    public init() {}

    /// True when it is time for a new route. `accuracy` is the GPS error in meters.
    public mutating func check(offset: Double, accuracy: Double, speed: Double) -> Bool {
        let allowed = max(45, min(accuracy, 60) * 1.5)
        if offset <= allowed { misses = 0; return false }
        // Standing still in a parking lot isn't a wrong turn.
        guard speed > 2 else { return false }
        misses += offset > 120 ? 2 : 1
        guard misses >= 4 else { return false }
        misses = 0
        return true
    }
}
