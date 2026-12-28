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
    // The speech model may omit commas or spread a repeated hesitation across a sentence.
    private static let leadingFiller = try! NSRegularExpression(pattern: #"(?i)^(?:(?:um|uh|erm),[ \t]+)+"#)
    private static let middleFiller = try! NSRegularExpression(pattern: #"(?i)(?:,[ \t]+(?:um|uh|erm))+(?=,[ \t]+)"#)
    private static let repeatedFiller = try! NSRegularExpression(
        pattern: #"(?i)(^|[ \t]+)(?:um|uh|erm)(?:(?:[ \t]*,[ \t]*|[ \t]+)(?:um|uh|erm))+(,?[ \t]+|(?=[.!?]?$))"#
    )
    private static let literalPrefix = try! NSRegularExpression(
        pattern: #"(?i)\b(?:type|spell|literal|quote)(?:[ \t]+(?:the|word|phrase|exactly|out|letters))*,?$"#
    )
    private static let standaloneFiller = try! NSRegularExpression(pattern: #"(?i)(?:^|(?<=[ \t]))(?:um|uh|erm),?[ \t]+"#)
    private static let trailingFiller = try! NSRegularExpression(pattern: #"(?i)[ \t]+(?:um|uh|erm)(?=[.!?]?$)"#)

    public static func apply(_ text: String, mode: DictationMode) -> String {
        guard mode == .smart else { return text }
        guard text.range(of: #"[\"“”‘`]|(?<!\p{L})’|’(?!\p{L})"#, options: .regularExpression) == nil else { return text }

        let range = NSRange(text.startIndex..., in: text)
        var cleaned = text
        for match in repeatedFiller.matches(in: text, range: range).reversed() {
            guard let filler = Range(match.range, in: text) else { continue }
            let prefix = NSRange(text.startIndex..<filler.lowerBound, in: text)
            guard literalPrefix.firstMatch(in: text, options: .withTransparentBounds, range: prefix) == nil,
                  text[filler.upperBound...].range(of: #"(?i)^(?:is|means)\b"#, options: .regularExpression) == nil
            else { continue }
            let betweenWords = match.range(at: 1).length > 0 && match.range(at: 2).length > 0
            let replacement = betweenWords ? " " : ""
            cleaned = (cleaned as NSString).replacingCharacters(in: match.range, with: replacement)
        }
        if cleaned != text, cleaned.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)).isEmpty {
            return ""
        }
        guard cleaned.range(of: #"(?i)(?:\b(?:type|spell|literal|quote)\b|\b(?:um|uh|erm)\s+(?:is|means)\b)"#, options: .regularExpression) == nil
        else { return cleaned }

        let withoutLeading = leadingFiller.stringByReplacingMatches(
            in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: ""
        )
        // Retain case as recognized. A leading lowercase replacement can be an identifier.
        let withoutDelimited = middleFiller.stringByReplacingMatches(
            in: withoutLeading, range: NSRange(withoutLeading.startIndex..., in: withoutLeading), withTemplate: ""
        )
        let withoutStandalone = standaloneFiller.stringByReplacingMatches(
            in: withoutDelimited, range: NSRange(withoutDelimited.startIndex..., in: withoutDelimited), withTemplate: ""
        )
        return trailingFiller.stringByReplacingMatches(
            in: withoutStandalone, range: NSRange(withoutStandalone.startIndex..., in: withoutStandalone), withTemplate: ""
        )
    }
}
