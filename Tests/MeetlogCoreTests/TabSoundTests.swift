import Foundation
import MeetlogCore
import Testing

@Suite struct TabSoundTests {
    private static let video = "Some video - YouTube"
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func others(_ start: TimeInterval, _ end: TimeInterval) -> Segment {
        Segment(speaker: .others, start: start, end: end, text: "Welcome back to the show")
    }

    private func me(_ start: TimeInterval, _ end: TimeInterval) -> Segment {
        Segment(speaker: .me, start: start, end: end, text: "Yes")
    }

    private func readings(
        _ times: Range<Int>, isMuted: Bool? = true, title: String? = video, tiles: [MeetTile]? = nil
    ) -> [SpeakerReading] {
        times.map { time in
            SpeakerReading(
                time: TimeInterval(time) + 0.6,
                people: tiles.map { CallPeople(tiles: $0, ownNames: ["Me Myself"]) },
                meetCode: nil,
                isMuted: isMuted,
                soundTabTitle: title)
        }
    }

    private func tile(
        _ name: String, meter: MeetTile.Meter, isSmall: Bool = false, isLastSpeaker: Bool = false
    ) -> MeetTile {
        MeetTile(name: name, isSmall: isSmall, meter: meter, isLastSpeaker: isLastSpeaker)
    }

    private func edited(_ segments: [Segment], _ readings: [SpeakerReading]) -> [Segment] {
        TabSound.replacedByNotes(in: segments, readings: readings, start: start, timeZone: .gmt)
    }

    private func note(
        _ start: TimeInterval, _ end: TimeInterval, until time: String, title: String = video
    ) -> Segment {
        let text = "Not recorded until \(time) because of sound from \"\(title)\"."
        return Segment(speaker: .note, start: start, end: end, text: text)
    }

    @Test func hiddenMeetPageLeavesTheSoundOut() {
        #expect(edited([others(2, 8)], readings(0..<10)) == [note(2, 8, until: "08:00:08")])
    }

    @Test func silentMetersLeaveTheSoundOut() {
        let tiles = [
            tile("Anna", meter: .silent, isLastSpeaker: true),
            tile("Ben", meter: .none),
            tile("Me Myself", meter: .sound, isSmall: true),
        ]
        #expect(edited([others(2, 8)], readings(0..<10, tiles: tiles)) == [note(2, 8, until: "08:00:08")])
    }

    @Test(arguments: [["Anna"], ["Anna", "Ben"]])
    func speechInTheMeetingStays(speakers: [String]) {
        let tiles = speakers.map { tile($0, meter: .sound) }
        #expect(edited([others(2, 8)], readings(0..<10, tiles: tiles)) == [others(2, 8)])
    }

    @Test(arguments: [false, nil])
    func staysUnlessMuted(isMuted: Bool?) {
        #expect(edited([others(2, 8)], readings(0..<10, isMuted: isMuted)) == [others(2, 8)])
    }

    @Test func staysWithoutATabThatPlays() {
        #expect(edited([others(2, 8)], readings(0..<10, title: nil)) == [others(2, 8)])
        #expect(edited([others(2, 8)], []) == [others(2, 8)])
    }

    @Test func needsMoreThanHalfOfTheSegment() {
        let tabReadings = readings(0..<4) + readings(4..<10, title: nil)
        #expect(edited([others(0, 8)], tabReadings) == [others(0, 8)])
        #expect(edited([others(0, 7)], tabReadings) == [note(0, 7, until: "08:00:07")])
    }

    @Test func aRunHasOneNoteAndKeepsMyLines() {
        let segments = [others(1, 3), me(3, 4), others(4, 9)]
        #expect(edited(segments, readings(0..<10)) == [me(3, 4), note(1, 9, until: "08:00:09")])
    }

    @Test func speechOfTheOthersSplitsARun() {
        let tabReadings = readings(0..<4) + readings(4..<8, title: nil) + readings(8..<12)
        #expect(
            edited([others(1, 3), others(5, 7), others(9, 11)], tabReadings) == [
                others(5, 7), note(1, 3, until: "08:00:03"), note(9, 11, until: "08:00:11"),
            ])
    }

    @Test func anotherTabSplitsARun() {
        let tabReadings = readings(0..<4) + readings(4..<8, title: "Radio")
        #expect(
            edited([others(1, 3), others(5, 7)], tabReadings) == [
                note(1, 3, until: "08:00:03"), note(5, 7, until: "08:00:07", title: "Radio"),
            ])
    }

    @Test func titleIsOnOneLineAndCut() {
        let title = "Some\nvideo " + String(repeating: "a", count: 200)
        let cutTitle = "Some video " + String(repeating: "a", count: 109) + "…"
        #expect(
            edited([others(2, 8)], readings(0..<10, title: title)) == [note(2, 8, until: "08:00:08", title: cutTitle)])
    }

    @Test func noteHasTheFormOfALineAndNoSpeakerName() {
        let tabReadings = readings(0..<10, tiles: [tile("Anna", meter: .silent, isLastSpeaker: true)])
        let named = SpeakerNames.named(edited([others(2, 8)], tabReadings), readings: tabReadings)
        #expect(
            Transcript.lines(named, start: start, timeZone: .gmt)
                == "[08:00:02] Note: Not recorded until 08:00:08 because of sound from \"Some video - YouTube\".")
    }
}
