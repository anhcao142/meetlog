import Foundation
import MeetlogCore

struct TranscriptDocument {
    private static let newline = UInt8(ascii: "\n")
    private static let colon = UInt8(ascii: ":")
    private static let space = UInt8(ascii: " ")
    private static let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
    private static let time = Array("[00:00:00] ".utf8)
    private static let unnamedLabels = Speaker.allCases.map { Array("\($0.rawValue): ".utf8) }

    let title: String
    let date: Date
    let speakerNames: [String]
    let spokenText: String
    private let cuts: [NSRange]

    init(contents: String, fileName: String, modification: Date, timeZone: TimeZone) {
        let bytes = Array(contents.utf8)
        var names: [ArraySlice<UInt8>] = []
        var cuts: [NSRange] = []
        var spoken: [UInt8] = []
        spoken.reserveCapacity(bytes.count)
        var rest = bytes[...]
        var location = 0

        let firstLine = rest.prefix { $0 != Self.newline }
        let heading = Self.heading(
            String(decoding: firstLine, as: UTF8.self), fileName: fileName, timeZone: timeZone)
        title = heading?.title ?? fileName
        date = heading?.date ?? modification
        if heading != nil {
            rest = rest[firstLine.endIndex...].drop { $0 == Self.newline }
            location = Self.utf16Length(of: bytes[..<rest.startIndex])
            cuts.append(NSRange(location: 0, length: location))
        }

        for (index, line) in rest.split(separator: Self.newline, omittingEmptySubsequences: false).enumerated() {
            if index > 0 {
                spoken.append(Self.newline)
                location += 1
            }
            var said = line
            if Self.startsWithTime(line) {
                said = line.dropFirst(Self.time.count)
                if let label = Self.unnamedLabels.first(where: { said.starts(with: $0) }) {
                    said = said.dropFirst(label.count)
                } else if let name = Self.name(in: said), !names.contains(name) {
                    names.append(name)
                }
                cuts.append(NSRange(location: location, length: line.count - said.count))
            }
            spoken.append(contentsOf: said)
            location += Self.utf16Length(of: line)
        }

        speakerNames = names.map { String(decoding: $0, as: UTF8.self) }
        spokenText = String(decoding: spoken, as: UTF8.self).withoutMarks
        self.cuts = cuts
    }

    func range(ofSpoken range: NSRange) -> NSRange {
        let start = location(ofSpoken: range.location)
        let last = location(ofSpoken: range.location + range.length - 1)
        return NSRange(location: start, length: last + 1 - start)
    }

    private func location(ofSpoken spokenLocation: Int) -> Int {
        var location = spokenLocation
        for cut in cuts {
            if cut.location > location { break }
            location += cut.length
        }
        return location
    }

    private static func heading(_ line: String, fileName: String, timeZone: TimeZone) -> (title: String, date: Date)? {
        guard let separator = line.range(of: ", ", options: .backwards) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        guard let date = formatter.date(from: String(line[separator.upperBound...])) else { return nil }

        var appName = String(line[..<separator.lowerBound])
        var title: String?
        if appName.hasSuffix(")"), let bracket = appName.range(of: " (", options: .backwards) {
            title = String(appName[..<bracket.lowerBound])
            appName = String(appName[bracket.upperBound...].dropLast())
        }
        let writtenName = Transcript.fileName(
            RecordingInfo(appName: appName, start: date), title: title, timeZone: timeZone)
        guard isName(fileName, copyOf: (writtenName as NSString).deletingPathExtension) else { return nil }
        guard let title, !title.isEmpty else { return (appName, date) }
        return (title, date)
    }

    private static func isName(_ name: String, copyOf original: String) -> Bool {
        if name == original { return true }
        guard name.hasPrefix(original + " ") else { return false }
        return Int(name.dropFirst(original.count + 1)) != nil
    }

    private static func startsWithTime(_ line: ArraySlice<UInt8>) -> Bool {
        guard line.count >= time.count else { return false }
        return zip(line, time).allSatisfy { byte, sample in
            digits.contains(sample) ? digits.contains(byte) : byte == sample
        }
    }

    private static func name(in said: ArraySlice<UInt8>) -> ArraySlice<UInt8>? {
        guard let end = said.firstIndex(of: colon), end > said.startIndex else { return nil }
        return said[(end + 1)...].first == space ? said[..<end] : nil
    }

    private static func utf16Length(of bytes: ArraySlice<UInt8>) -> Int {
        bytes.reduce(0) { length, byte in
            let isContinuation = byte & 0b1100_0000 == 0b1000_0000
            let startsPair = byte >= 0b1111_0000
            return length + (isContinuation ? 0 : 1) + (startsPair ? 1 : 0)
        }
    }
}
