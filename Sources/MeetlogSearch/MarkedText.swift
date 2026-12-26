import Foundation

public struct MarkedText: Sendable, Equatable {
    static let start = "\u{2}"
    static let end = "\u{3}"

    public let text: String
    public let marks: [NSRange]

    init(text: String, marks: [NSRange]) {
        self.text = text
        self.marks = marks
    }

    init(marked: String) {
        var plain = String.UnicodeScalarView()
        var marks: [NSRange] = []
        var location = 0
        var markStart = 0
        for scalar in marked.unicodeScalars {
            if scalar == Unicode.Scalar(Self.start) {
                markStart = location
            } else if scalar == Unicode.Scalar(Self.end) {
                marks.append(NSRange(location: markStart, length: location - markStart))
            } else {
                plain.append(scalar)
                location += UTF16.width(scalar)
            }
        }
        text = String(plain)
        self.marks = marks
    }
}

extension String {
    // SQLite ends a text at a zero byte. A space keeps the length, so the marks stay at the right place.
    var withoutMarks: String {
        guard utf8.contains(where: { $0 < UInt8(ascii: "\t") }) else { return self }
        return String(decoding: utf8.map { $0 < UInt8(ascii: "\t") ? UInt8(ascii: " ") : $0 }, as: UTF8.self)
    }
}
