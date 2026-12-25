import Foundation

public enum TabSound {
    private static let titleLimit = 120

    private struct Run {
        let title: String
        let start: TimeInterval
        var end: TimeInterval
    }

    public static func replacedByNotes(
        in segments: [Segment], readings: [SpeakerReading], start: Date, timeZone: TimeZone
    ) -> [Segment] {
        let spans = ReadingSpan.spans(of: readings).filter { isTabSoundOnly($0.reading) }
        var kept: [Segment] = []
        var runs: [Run] = []
        var isRunOpen = false
        for segment in segments.sorted(by: { $0.start < $1.start }) {
            guard segment.speaker == .others else {
                kept.append(segment)
                continue
            }
            guard let title = tabTitle(in: segment, spans: spans) else {
                kept.append(segment)
                isRunOpen = false
                continue
            }
            if isRunOpen, let run = runs.last, run.title == title {
                runs[runs.count - 1].end = max(run.end, segment.end)
            } else {
                runs.append(Run(title: title, start: segment.start, end: segment.end))
                isRunOpen = true
            }
        }
        let clock = Transcript.clock(timeZone: timeZone)
        return kept + runs.map { note(for: $0, end: clock.string(from: start + $0.end)) }
    }

    // An unreadable page counts as silent, because watching a video in another tab hides the page of the call.
    private static func isTabSoundOnly(_ reading: SpeakerReading) -> Bool {
        let hasMeterSound = reading.people?.hasMeterSound ?? false
        return reading.isMuted == true && !hasMeterSound
    }

    private static func tabTitle(in segment: Segment, spans: [ReadingSpan]) -> String? {
        let durations = ReadingSpan.durations(of: spans, in: segment, by: \.soundTabTitle)
        guard durations.values.reduce(0, +) * 2 > segment.end - segment.start else { return nil }
        return durations.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }

    private static func note(for run: Run, end: String) -> Segment {
        var title = Transcript.onOneLine(run.title)
        if title.count > titleLimit {
            title = "\(title.prefix(titleLimit))…"
        }
        return Segment(
            speaker: .note,
            start: run.start,
            end: run.end,
            text: "Not recorded until \(end) because of sound from \"\(title)\".")
    }
}
