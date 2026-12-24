import Foundation

public enum Transcript {
    private static let echoWordMinimum = 3
    private static let echoPercent = 70
    private static let echoMargin: TimeInterval = 2

    public static func withoutEcho(_ segments: [Segment]) -> [Segment] {
        let others = segments.filter { $0.speaker == .others }.sorted { $0.start < $1.start }
        let othersWords = others.map { words(in: $0.text) }
        let myIndices = segments.indices
            .filter { segments[$0].speaker == .me }
            .sorted { segments[$0].start < segments[$1].start }

        var echoIndices: Set<Int> = []
        var windowStart = 0
        for index in myIndices {
            let segment = segments[index]
            let earliest = segment.start - echoMargin
            let latest = segment.end + echoMargin
            while windowStart < others.count, others[windowStart].end <= earliest {
                windowStart += 1
            }

            var nearbyWords: [String] = []
            for position in windowStart..<others.count {
                if others[position].start >= latest { break }
                if others[position].end > earliest {
                    nearbyWords += othersWords[position]
                }
            }
            if isEcho(words(in: segment.text), of: nearbyWords) {
                echoIndices.insert(index)
            }
        }
        return segments.indices.filter { !echoIndices.contains($0) }.map { segments[$0] }
    }

    public static func lines(_ segments: [Segment], start: Date, timeZone: TimeZone) -> String {
        let clock = formatter("HH:mm:ss", timeZone: timeZone)
        var lines: [String] = []
        for segment in segments.sorted(by: { $0.start < $1.start }) {
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            let time = clock.string(from: start + segment.start)
            lines.append("[\(time)] \(segment.speaker.rawValue): \(text)")
        }
        return lines.joined(separator: "\n")
    }

    public static func document(_ segments: [Segment], info: RecordingInfo, timeZone: TimeZone) -> String {
        let date = formatter("yyyy-MM-dd HH:mm", timeZone: timeZone).string(from: info.start)
        let header = "\(info.appName), \(date)\n"
        let body = lines(withoutEcho(segments), start: info.start, timeZone: timeZone)
        if body.isEmpty { return header }
        return "\(header)\n\(body)\n"
    }

    public static func fileName(_ info: RecordingInfo, timeZone: TimeZone) -> String {
        let date = formatter("yyyy-MM-dd HH.mm.ss", timeZone: timeZone).string(from: info.start)
        return "\(date) \(info.appName).txt"
    }

    private static func isEcho(_ spoken: [String], of heard: [String]) -> Bool {
        if spoken.count < echoWordMinimum { return false }
        return commonWordCount(spoken, heard) * 100 >= spoken.count * echoPercent
    }

    private static func commonWordCount(_ first: [String], _ second: [String]) -> Int {
        var counts = Array(repeating: 0, count: second.count + 1)
        for word in first {
            var diagonal = 0
            for (position, other) in second.enumerated() {
                let above = counts[position + 1]
                counts[position + 1] = word == other ? diagonal + 1 : max(above, counts[position])
                diagonal = above
            }
        }
        return counts[second.count]
    }

    private static func words(in text: String) -> [String] {
        let plain = text.lowercased().filter { $0 != "'" && $0 != "’" }
        return plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func formatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}
