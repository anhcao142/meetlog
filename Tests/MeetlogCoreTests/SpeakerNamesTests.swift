import Foundation
import MeetlogCore
import Testing

@Suite struct SpeakerNamesTests {
    private func others(_ start: TimeInterval, _ end: TimeInterval) -> Segment {
        Segment(speaker: .others, start: start, end: end, text: "Can we ship it?")
    }

    private func reading(
        _ time: TimeInterval, speaking: String? = nil, silent: [String] = [], ownNames: Set<String> = []
    ) -> SpeakerReading {
        var tiles = silent.map { MeetTile(name: $0, isSmall: false, meter: .silent, isLastSpeaker: false) }
        if let speaking {
            tiles.append(MeetTile(name: speaking, isSmall: false, meter: .sound, isLastSpeaker: false))
        }
        return SpeakerReading(time: time, people: CallPeople(tiles: tiles, ownNames: ownNames), meetCode: nil)
    }

    private func marked(_ time: TimeInterval, _ name: String) -> SpeakerReading {
        let tiles = [
            MeetTile(name: name, isSmall: false, meter: .none, isLastSpeaker: true),
            MeetTile(name: "Cleo", isSmall: false, meter: .silent, isLastSpeaker: false),
        ]
        return SpeakerReading(time: time, people: CallPeople(tiles: tiles, ownNames: []), meetCode: nil)
    }

    private func unknown(_ time: TimeInterval) -> SpeakerReading {
        SpeakerReading(time: time, people: nil, meetCode: nil)
    }

    private func names(_ segments: [Segment], _ readings: [SpeakerReading]) -> [String?] {
        SpeakerNames.named(segments, readings: readings).map(\.name)
    }

    @Test func namesOthersOnly() {
        let segments = [
            Segment(speaker: .me, start: 10, end: 11, text: "Yes"),
            Segment(speaker: .others, start: 10, end: 11, text: "Can we ship it?"),
        ]
        let readings = [reading(10.6, speaking: "Anna", silent: ["Ben"])]
        let named = SpeakerNames.named(segments, readings: readings)
        #expect(
            named == [
                segments[0],
                Segment(speaker: .others, name: "Anna", start: 10, end: 11, text: "Can we ship it?"),
            ])
    }

    @Test func noReadingsMeanNoNames() {
        #expect(names([others(0, 5)], []) == [nil])
    }

    @Test func nameNeedsMoreThanHalfOfTheTime() {
        let readings = [
            reading(10.5, speaking: "Anna", silent: ["Ben"]),
            reading(12.5, speaking: "Ben", silent: ["Anna"]),
        ]
        let shift = 0.6
        let change = 12.5 - shift
        #expect(names([others(change - 1, change + 1)], readings) == [nil])
        #expect(names([others(change - 1.1, change + 0.9)], readings) == ["Anna"])
        #expect(names([others(change - 0.9, change + 1.1)], readings) == ["Ben"])
    }

    @Test func addsUpTheTurnsOfOneName() {
        let readings = [
            reading(10.6, speaking: "Anna", silent: ["Ben"]),
            reading(11.6, speaking: "Ben", silent: ["Anna"]),
            reading(12.6, speaking: "Anna", silent: ["Ben"]),
        ]
        #expect(names([others(10, 14)], readings) == ["Anna"])
    }

    @Test func readingHoldsTwoSecondsAtMost() {
        let readings = [reading(10.6, speaking: "Anna", silent: ["Ben"]), reading(30.6, silent: ["Anna", "Ben"])]
        #expect(names([others(10, 13.9)], readings) == ["Anna"])
        #expect(names([others(10, 14.1)], readings) == [nil])
    }

    @Test func readingsMoveEarlier() {
        let readings = [reading(10.6, speaking: "Anna", silent: ["Ben"])]
        #expect(names([others(9, 10), others(10, 12), others(12.1, 12.5)], readings) == [nil, "Anna", nil])
    }

    @Test func unknownReadingEndsATurn() {
        let readings = [reading(10.6, speaking: "Anna", silent: ["Ben"]), unknown(11.1)]
        #expect(names([others(10, 10.9), others(10, 12)], readings) == ["Anna", nil])
    }

    @Test func lastSpeakerMarkCountsForLongLinesOnly() {
        let readings = [marked(10.5, "Anna"), marked(12, "Anna"), marked(13.5, "Anna")]
        #expect(names([others(10, 11.75), others(10, 12), others(10, 14)], readings) == [nil, "Anna", "Anna"])
    }

    @Test func meterCountsForShortLinesBesideTheMark() {
        let readings = [marked(10.5, "Anna"), reading(11, speaking: "Ben"), marked(12, "Anna")]
        #expect(names([others(10.25, 11.25), others(9.9, 10.75)], readings) == ["Ben", nil])
    }

    @Test func markDoesNotAddToTheMeterInAShortLine() {
        let readings = [marked(10.5, "Anna"), reading(11.5, speaking: "Anna", silent: ["Ben"]), unknown(12)]
        #expect(names([others(10, 11.5)], readings) == [nil])
    }

    @Test func bothKindsOfEvidenceAddUpInALongLine() {
        let readings = [marked(10.5, "Anna"), reading(11.5, speaking: "Anna", silent: ["Ben"]), unknown(12.5)]
        #expect(names([others(10, 13)], readings) == ["Anna"])
    }

    @Test func meterOfSomeoneElseCountsAgainstTheMark() {
        let readings = [
            marked(10.5, "Anna"), marked(12, "Anna"), reading(12.5, speaking: "Ben"), unknown(13.5),
        ]
        #expect(names([others(10, 13), others(10, 12.5)], readings) == [nil, "Anna"])
    }

    @Test func onlyPersonKeepsTheNameWhileTheTabIsHidden() {
        let readings = [
            reading(10, speaking: "Anna"), unknown(11.5), unknown(13), unknown(600), reading(601.5, silent: ["Anna"]),
        ]
        let segments = [others(9.5, 10.5), others(300, 310), others(600, 605)]
        #expect(names(segments, readings) == ["Anna", "Anna", "Anna"])
    }

    @Test func onlyPersonNeedsAKnownReadingOnBothSides() {
        let readings = [unknown(0), reading(20, silent: ["Anna"]), reading(40, silent: ["Anna"]), unknown(41)]
        let segments = [others(10, 19), others(10, 19.5), others(39, 45), others(39.5, 45)]
        #expect(names(segments, readings) == [nil, "Anna", "Anna", nil])
    }

    @Test func oneKnownReadingIsNotEnoughForTheOnlyPerson() {
        #expect(names([others(9, 15)], [reading(10, silent: ["Anna"])]) == [nil])
    }

    @Test func secondNameInTheCallTurnsTheOnlyPersonRuleOff() {
        let readings = [
            reading(10, silent: ["Anna"]), reading(20, silent: ["Anna"]), reading(500, silent: ["Ben"]),
        ]
        #expect(names([others(12, 15)], readings) == [nil])
    }

    @Test func onlyNameBesideASharedScreenIsNotTheOnlyPerson() {
        let tiles = [
            MeetTile(name: nil, isSmall: false, meter: .none, isLastSpeaker: false),
            MeetTile(name: "Me Myself", isSmall: true, meter: .silent, isLastSpeaker: false),
            MeetTile(name: "Anna", isSmall: true, meter: .none, isLastSpeaker: true),
        ]
        let people = CallPeople(tiles: tiles, ownNames: ["Me Myself"])
        let readings = [10, 11, 12, 13, 500].map { SpeakerReading(time: $0, people: people, meetCode: nil) }
        #expect(names([others(10, 13), others(200, 205)], readings) == ["Anna", nil])
    }

    @Test func ownSmallTileBesideATileWithoutNameKeepsTheOnlyPerson() {
        let ownTile = MeetTile(name: "Me Myself", isSmall: true, meter: .silent, isLastSpeaker: false)
        let readings = [(10, nil), (11, "Anna"), (500, "Anna")].map { (time: TimeInterval, name: String?) in
            let otherTile = MeetTile(name: name, isSmall: false, meter: .none, isLastSpeaker: false)
            let people = CallPeople(tiles: [otherTile, ownTile], ownNames: ["My Account"])
            return SpeakerReading(time: time, people: people, meetCode: nil)
        }
        #expect(names([others(200, 205)], readings) == ["Anna"])
    }

    @Test func ownNameFoundLaterCountsForTheWholeCall() {
        let readings = [
            reading(10, speaking: "Me Myself"),
            reading(20, silent: ["Anna"], ownNames: ["Me Myself"]),
            reading(30, silent: ["Anna"]),
        ]
        #expect(names([others(9.5, 10.5), others(22, 25)], readings) == ["Anna", "Anna"])
    }
}
