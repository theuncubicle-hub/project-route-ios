import Foundation

public enum SpokenStop {
    /// Strip only an anchored command. Never infer a particular branch or address.
    public static func query(_ speech: String) -> String {
        let words = speech.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.replacingOccurrences(
            of: #"^(?:please\s+)?(?:take me to|add a stop at|stop at|go to|find|add)\s+"#,
            with: "", options: [.regularExpression, .caseInsensitive]
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
