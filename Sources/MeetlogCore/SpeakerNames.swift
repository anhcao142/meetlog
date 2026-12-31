import Foundation

public enum SpeakerNames {
    // Meet leaves the last speaker mark on a person who stopped, so it can name the wrong person in a short line.
    private static let markedLineMinimum: TimeInterval = 2

    public static func named(_ segments: [Segment], readings: [SpeakerReading]) -> [Segment] {
        let otherNames = otherNames(in: readings)
        let onlyName = onlyOtherName(in: readings)
        let spans = ReadingSpan.spans(of: readings)
        let speakerSpans = spans.filter { span in
            span.reading.people?.activeSpeaker.map { otherNames.contains($0.name) } == true
        }
        let knownTimes = spans.filter { $0.reading.people != nil }.map(\.start)

        return segments.map { segment in
            guard segment.speaker == .others else { return segment }
            var name = mainName(in: segment, spans: speakerSpans)
            if name == nil, isBetween(knownTimes, segment) {
                name = onlyName
            }
            return Segment(
                speaker: segment.speaker, name: name, start: segment.start, end: segment.end, text: segment.text)
        }
    }

    static func onlyOtherName(in readings: [SpeakerReading]) -> String? {
        let ownNames = ownNames(in: readings)
        guard readings.allSatisfy({ ($0.people?.smallOtherNames ?? []).isSubset(of: ownNames) }) else { return nil }
        let otherNames = otherNames(in: readings)
        return otherNames.count == 1 ? otherNames.first : nil
    }

    private static func otherNames(in readings: [SpeakerReading]) -> Set<String> {
        let people = readings.compactMap(\.people)
        return people.reduce(into: Set<String>()) { $0.formUnion($1.otherNames) }.subtracting(ownNames(in: readings))
    }

    // Meet may show which name is the user's own only after someone joins, so it counts for earlier readings too.
    private static func ownNames(in readings: [SpeakerReading]) -> Set<String> {
        readings.compactMap(\.people).reduce(into: Set<String>()) { $0.formUnion($1.ownNames) }
    }

    private static func mainName(in segment: Segment, spans: [ReadingSpan]) -> String? {
        let segmentDuration = segment.end - segment.start
        let meterSpans = spans.filter { $0.reading.people?.activeSpeaker?.evidence == .meter }
        let meterDurations = durations(of: meterSpans, in: segment)
        if let name = meterDurations.first(where: { $0.value * 2 > segmentDuration })?.key { return name }
        guard segmentDuration >= markedLineMinimum else { return nil }

        let meterTotal = meterDurations.values.reduce(0, +)
        for (name, duration) in durations(of: spans, in: segment) {
            let otherMeterDuration = meterTotal - meterDurations[name, default: 0]
            if (duration - otherMeterDuration) * 2 > segmentDuration { return name }
        }
        return nil
    }

    private static func durations(of spans: [ReadingSpan], in segment: Segment) -> [String: TimeInterval] {
        ReadingSpan.durations(of: spans, in: segment) { $0.people?.activeSpeaker?.name }
    }

    private static func isBetween(_ knownTimes: [TimeInterval], _ segment: Segment) -> Bool {
        guard knownTimes.count > 1, let first = knownTimes.first, let last = knownTimes.last else { return false }
        return first <= segment.end && last >= segment.start
    }
}
