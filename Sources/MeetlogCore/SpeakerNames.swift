import Foundation

public enum SpeakerNames {
    private static let holdLimit: TimeInterval = 2
    // Meet marks a speaker 0.5 to 0.9 s after the speech starts.
    private static let readingDelay: TimeInterval = 0.6
    // Meet leaves the last speaker mark on a person who stopped, so it can name the wrong person in a short line.
    private static let markedLineMinimum: TimeInterval = 2

    private struct Turn {
        let speaker: ActiveSpeaker
        let start: TimeInterval
        let end: TimeInterval
    }

    public static func named(_ segments: [Segment], readings: [SpeakerReading]) -> [Segment] {
        let people = readings.compactMap(\.people)
        // Meet may show which name is the user's own only after someone joins, so it counts for earlier readings too.
        let ownNames = people.reduce(into: Set<String>()) { $0.formUnion($1.ownNames) }
        let otherNames = people.reduce(into: Set<String>()) { $0.formUnion($1.otherNames) }.subtracting(ownNames)
        let onlyName = otherNames.count == 1 ? otherNames.first : nil
        let turns = turns(in: readings).filter { otherNames.contains($0.speaker.name) }
        let knownTimes = readings.filter { $0.people != nil }.map { $0.time - readingDelay }

        return segments.map { segment in
            guard segment.speaker == .others else { return segment }
            var name = mainName(in: segment, turns: turns)
            if name == nil, isBetween(knownTimes, segment) {
                name = onlyName
            }
            return Segment(
                speaker: segment.speaker, name: name, start: segment.start, end: segment.end, text: segment.text)
        }
    }

    private static func turns(in readings: [SpeakerReading]) -> [Turn] {
        var turns: [Turn] = []
        for (index, reading) in readings.enumerated() {
            guard let speaker = reading.people?.activeSpeaker else { continue }
            var holdTime = holdLimit
            if index + 1 < readings.count {
                holdTime = min(holdTime, readings[index + 1].time - reading.time)
            }
            let start = reading.time - readingDelay
            turns.append(Turn(speaker: speaker, start: start, end: start + holdTime))
        }
        return turns
    }

    private static func mainName(in segment: Segment, turns: [Turn]) -> String? {
        let segmentDuration = segment.end - segment.start
        let meterDurations = durations(of: turns.filter { $0.speaker.evidence == .meter }, in: segment)
        if let name = meterDurations.first(where: { $0.value * 2 > segmentDuration })?.key { return name }
        guard segmentDuration >= markedLineMinimum else { return nil }

        let meterTotal = meterDurations.values.reduce(0, +)
        for (name, duration) in durations(of: turns, in: segment) {
            let otherMeterDuration = meterTotal - meterDurations[name, default: 0]
            if (duration - otherMeterDuration) * 2 > segmentDuration { return name }
        }
        return nil
    }

    private static func durations(of turns: [Turn], in segment: Segment) -> [String: TimeInterval] {
        var durations: [String: TimeInterval] = [:]
        for turn in turns {
            let overlap = min(turn.end, segment.end) - max(turn.start, segment.start)
            if overlap > 0 {
                durations[turn.speaker.name, default: 0] += overlap
            }
        }
        return durations
    }

    private static func isBetween(_ knownTimes: [TimeInterval], _ segment: Segment) -> Bool {
        guard knownTimes.count > 1, let first = knownTimes.first, let last = knownTimes.last else { return false }
        return first <= segment.end && last >= segment.start
    }
}
