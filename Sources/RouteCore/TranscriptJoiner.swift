import Foundation

/// Keeps every word of a long spoken message.
/// On-device speech recognition starts a fresh segment after a pause, and its text then holds only the new
/// words. This joins the segments so a pause never wipes out what was said before it.
public struct TranscriptJoiner: Equatable {
    private var committed = ""
    private var partial = ""

    public init() {}

    /// Everything heard so far.
    public var text: String { Self.join(committed, partial) }

    /// Feed the recognizer's latest text for the current segment.
    public mutating func update(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        if Self.isNewSegment(old: partial, new: words) {
            committed = Self.join(committed, partial)
        }
        partial = words
    }

    /// The recognizer finished a segment (it may restart for the next words).
    public mutating func endSegment() {
        committed = Self.join(committed, partial)
        partial = ""
    }

    public mutating func reset() { self = TranscriptJoiner() }

    private static func words(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// Partial results revise their last words but keep their opening words.
    /// When the opening words change and the text did not grow, a new segment has started.
    static func isNewSegment(old: String, new: String) -> Bool {
        let before = words(old), after = words(new)
        guard !before.isEmpty, !after.isEmpty else { return false }
        if before.count >= 2 && after.count >= 2 && before.prefix(2) != after.prefix(2) && before[0] != after[0] {
            return true
        }
        return after.count < before.count && before[0] != after[0]
    }

    private static func join(_ a: String, _ b: String) -> String {
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return a + " " + b
    }
}
