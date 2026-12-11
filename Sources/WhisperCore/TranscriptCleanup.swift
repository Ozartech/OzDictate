import Foundation

public enum DictationMode: String, CaseIterable, Sendable {
    case smart, live, raw

    public var title: String {
        switch self {
        case .smart: "Smart cleanup"
        case .live: "Live preview"
        case .raw: "Raw"
        }
    }
}

public enum TranscriptCleanup {
    // Only remove standalone, comma-delimited hesitation sounds. Leave embedded
    // identifiers, quoted/literal text and ambiguous words such as “like” alone.
    private static let leadingFiller = try! NSRegularExpression(pattern: #"(?i)^(?:(?:um|uh|erm),[ \t]+)+"#)
    private static let middleFiller = try! NSRegularExpression(pattern: #"(?i)(?:,[ \t]+(?:um|uh|erm))+(?=,[ \t]+)"#)

    public static func apply(_ text: String, mode: DictationMode) -> String {
        guard mode == .smart else { return text }
        guard text.rangeOfCharacter(from: CharacterSet(charactersIn: "\"“”‘’`")) == nil,
              text.range(of: #"(?i)(?:\b(?:type|spell|literal|quote)\b|\b(?:um|uh|erm)\s+(?:is|means)\b)"#, options: .regularExpression) == nil
        else { return text }

        let withoutLeading = leadingFiller.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: ""
        )
        // Retain case as recognized. A leading lowercase replacement can be an identifier.
        return middleFiller.stringByReplacingMatches(
            in: withoutLeading, range: NSRange(withoutLeading.startIndex..., in: withoutLeading), withTemplate: ""
        )
    }
}
