import Foundation

struct SearchQuery {
    private static let lengthLimit = 500
    private static let quotes: Set<Unicode.Scalar> = ["\"", "“", "”", "„"]
    private static let lettersAndDigits = CharacterSet.alphanumerics.subtracting(.nonBaseCharacters)
    private static let stemMinimum = 3
    private static let finalEndings = ["ing", "ings", "ed", "ion", "ions", "ment", "ments", "ness"]
    private static let endings = [
        "ing", "ed", "er", "ment", "ness", "ion", "ation", "ization", "ize", "izing", "ized", "ate", "ating", "ated",
        "ity", "ive", "ively", "able", "ably", "ible", "ability", "ibility", "al", "ally", "ical", "ically", "ance",
        "ence", "ant", "ent", "ently", "ful", "fully", "ous", "ously", "ism", "ly", "es",
    ]

    private let phrases: [String]
    private let isLastUnfinished: Bool

    init(_ text: String) {
        let input = String(text.prefix(Self.lengthLimit)).lowercased().withoutMarks.unicodeScalars
        var phrases: [String] = []
        for (index, part) in input.split(omittingEmptySubsequences: false, whereSeparator: Self.quotes.contains)
            .enumerated()
        {
            let words = part.split(whereSeparator: \.properties.isWhitespace)
                .filter { $0.contains(where: Self.lettersAndDigits.contains) }
                .map { String($0) }
            let isQuoted = !index.isMultiple(of: 2)
            if !isQuoted {
                phrases += words
            } else if !words.isEmpty {
                phrases.append(words.joined(separator: " "))
            }
        }
        self.phrases = phrases
        isLastUnfinished = input.last.map(CharacterSet.alphanumerics.contains) ?? false
    }

    var expressions: [String] {
        guard let last = phrases.last else { return [] }
        let completions = completions(of: last)
        let strictExpression = expression(joinedBy: "AND", last: last, completions: [])
        if completions.isEmpty { return [strictExpression] }
        return [strictExpression, expression(joinedBy: "AND", last: last, completions: completions)]
    }

    var looseExpression: String? {
        guard phrases.count > 1, let last = phrases.last else { return nil }
        return expression(joinedBy: "OR", last: last, completions: completions(of: last))
    }

    private func expression(joinedBy operation: String, last: String, completions: [String]) -> String {
        let earlier = phrases.dropLast()
        let lastWord = (lastTerms(last) + completions.map(Self.term)).joined(separator: " OR ")
        let words = earlier.map(Self.term) + ["(\(lastWord))"]
        let anywhere = words.joined(separator: " \(operation) ")
        guard !earlier.isEmpty else { return anywhere }

        let start = earlier.joined(separator: " ") + " "
        let together = lastTerms(start + last) + completions.map { Self.term(start + $0) }
        return "(\(anywhere)) OR \(together.joined(separator: " OR "))"
    }

    private func lastTerms(_ phrase: String) -> [String] {
        // The index holds "plan" for "planning", and as a beginning that would also find "plant".
        let hasEnding = Self.finalEndings.contains { Self.stemLength(of: phrase, without: $0) >= Self.stemMinimum }
        if !isLastUnfinished || hasEnding { return [Self.term(phrase)] }
        // The index holds "pai" for "pay" but "payment" for "payment". It takes the "e" off "paye" and keeps the "y".
        let beginnings = phrase.hasSuffix("y") ? [phrase, phrase + "e"] : [phrase]
        return beginnings.map { Self.term($0) + "*" }
    }

    private static func term(_ phrase: String) -> String {
        "\"\(phrase)\""
    }

    // The index holds "meet" for "meeting", so the beginning "meeti" finds nothing until its ending is complete.
    private func completions(of phrase: String) -> [String] {
        guard isLastUnfinished else { return [] }
        var completions: [String] = []
        for ending in Self.endings {
            for length in (1..<ending.count).reversed() {
                let stemLength = Self.stemLength(of: phrase, without: String(ending.prefix(length)))
                guard stemLength >= Self.stemMinimum else { continue }
                completions.append(phrase + ending.dropFirst(length))
                break
            }
        }
        return completions
    }

    private static func stemLength(of phrase: String, without ending: String) -> Int {
        guard phrase.hasSuffix(ending) else { return 0 }
        let word = phrase.split(separator: " ").last ?? ""
        return word.count - ending.count
    }
}
