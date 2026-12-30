import Foundation

public enum SharedText {
    /// One draft from everything textual in a share. Apps often send the same words twice,
    /// or a link beside a text that already ends in it, so a part inside another is dropped.
    public static func draft(from parts: [String]) -> String {
        var kept: [(text: String, words: [Substring])] = []
        for part in parts {
            let text = part.trimmingCharacters(in: .whitespacesAndNewlines)
            // Whole words, so that one link is not taken for the start of a longer one.
            let words = text.split(whereSeparator: \.isWhitespace)
            guard !words.isEmpty, !kept.contains(where: { $0.words.contains(words) }) else { continue }
            kept.removeAll { words.contains($0.words) }
            kept.append((text, words))
        }
        return kept.map(\.text).joined(separator: "\n")
    }
}
