import Foundation
import MeetlogCore
import Testing

@Suite struct SpeakerReadingTests {
    private func tile(
        _ name: String?, isSmall: Bool = false, meter: MeetTile.Meter = .none, isLastSpeaker: Bool = false
    ) -> MeetTile {
        MeetTile(name: name, isSmall: isSmall, meter: meter, isLastSpeaker: isLastSpeaker)
    }

    private func speakingName(_ tiles: [MeetTile], ownNames: Set<String> = []) -> String? {
        CallPeople(tiles: tiles, ownNames: ownNames).activeSpeaker?.name
    }

    @Test func onlyMeterWithSoundSpeaks() {
        let tiles = [tile("Anna", meter: .sound), tile("Ben", meter: .silent), tile("Cleo")]
        #expect(speakingName(tiles) == "Anna")
    }

    @Test func soundWinsOverTheLastSpeaker() {
        #expect(speakingName([tile("Anna", meter: .sound), tile("Ben", isLastSpeaker: true)]) == "Anna")
    }

    @Test func twoMetersWithSoundTellNobody() {
        let tiles = [tile("Anna", meter: .sound), tile("Ben", meter: .sound, isLastSpeaker: true)]
        #expect(speakingName(tiles) == nil)
    }

    @Test func soundOfATileWithoutNameTellsNobody() {
        #expect(speakingName([tile(nil, meter: .sound)]) == nil)
        #expect(speakingName([tile("Anna", meter: .sound), tile(nil, meter: .sound)]) == nil)
    }

    @Test func ownSoundDoesNotCount() {
        let tiles = [tile("Me Myself", isSmall: true, meter: .sound), tile("Anna", meter: .sound)]
        #expect(speakingName(tiles) == "Anna")
        #expect(speakingName([tile("Me Myself", isSmall: true, meter: .sound), tile("Anna", meter: .silent)]) == nil)
    }

    @Test func lastSpeakerWithCameraOnSpeaks() {
        #expect(speakingName([tile("Anna", isLastSpeaker: true), tile("Ben", meter: .silent)]) == "Anna")
    }

    @Test func keepsTheEvidenceForTheSpeaker() {
        let withSound = CallPeople(tiles: [tile("Anna", meter: .sound, isLastSpeaker: true)], ownNames: [])
        #expect(withSound.activeSpeaker?.evidence == .meter)
        let withCamera = CallPeople(tiles: [tile("Anna", isLastSpeaker: true)], ownNames: [])
        #expect(withCamera.activeSpeaker?.evidence == .lastSpeakerMark)
    }

    @Test func lastSpeakerWithSilentMeterDoesNotSpeak() {
        #expect(speakingName([tile("Anna", meter: .silent, isLastSpeaker: true), tile("Ben")]) == nil)
    }

    @Test func ownLastSpeakerTellsNobody() {
        #expect(speakingName([tile("Me Myself", isSmall: true, isLastSpeaker: true), tile("Anna")]) == nil)
        let bothMarked = [tile("Me Myself", isSmall: true, isLastSpeaker: true), tile("Anna", isLastSpeaker: true)]
        #expect(speakingName(bothMarked) == nil)
    }

    @Test func twoLastSpeakersTellNobody() {
        #expect(speakingName([tile("Anna", isLastSpeaker: true), tile("Ben", isLastSpeaker: true)]) == nil)
    }

    @Test func nobodySpeaksWithoutMarks() {
        #expect(speakingName([tile("Anna"), tile("Ben", meter: .silent)]) == nil)
        #expect(speakingName([]) == nil)
    }

    @Test func sameNameIsOneName() {
        let people = CallPeople(tiles: [tile("Anna", meter: .sound), tile("Anna", meter: .sound)], ownNames: [])
        #expect(people.otherNames == ["Anna"])
        #expect(people.activeSpeaker?.name == "Anna")
    }

    @Test func leavesOutOwnNames() {
        let tiles = [
            tile("Me Myself", isSmall: true),
            tile("Me Myself", meter: .sound),
            tile("Anna", meter: .silent),
        ]
        for knownName in ["My Account", "Me Myself"] {
            let people = CallPeople(tiles: tiles, ownNames: [knownName])
            #expect(people.ownNames == ["Me Myself", knownName])
            #expect(people.otherNames == ["Anna"])
            #expect(people.activeSpeaker == nil)
        }
    }

    @Test func smallTilesBesideASharedScreenAreNotAllOwn() {
        let tiles = [
            tile(nil),
            tile("Me Myself", isSmall: true, meter: .silent),
            tile("Anna", isSmall: true, isLastSpeaker: true),
        ]
        let people = CallPeople(tiles: tiles, ownNames: ["Me Myself"])
        #expect(people.ownNames == ["Me Myself"])
        #expect(people.otherNames == ["Anna"])
        #expect(people.activeSpeaker?.name == "Anna")
        #expect(people.smallOtherNames == ["Anna"])
    }

    @Test func smallTilesTellNoNamesWithoutAKnownOwnName() {
        let tiles = [
            tile(nil),
            tile("Me Myself", isSmall: true, meter: .sound),
            tile("Anna", isSmall: true),
        ]
        let people = CallPeople(tiles: tiles, ownNames: ["My Account"])
        #expect(people.ownNames == ["My Account"])
        #expect(people.otherNames.isEmpty)
    }

    @Test func onlySmallTileBesideATileWithoutNameIsNotOwn() {
        let people = CallPeople(tiles: [tile(nil), tile("Anna", isSmall: true)], ownNames: ["Me Myself"])
        #expect(people.ownNames == ["Me Myself"])
        #expect(people.otherNames.isEmpty)
    }

    @Test func onlySmallTileIsOwnWithoutAKnownOwnName() {
        let ownTile = tile("Me Myself", isSmall: true)
        let withOwnSmallTile = CallPeople(tiles: [ownTile, tile("Anna")], ownNames: ["My Account"])
        #expect(withOwnSmallTile.otherNames == ["Anna"])
        #expect(withOwnSmallTile.smallOtherNames == [])
        let withoutOwnSmallTile = [tile("Me Myself"), tile("Anna", isSmall: true)]
        let people = CallPeople(tiles: withoutOwnSmallTile, ownNames: ["Me Myself"])
        #expect(people.ownNames == ["Me Myself"])
        #expect(people.otherNames == ["Anna"])
    }

    @Test func survivesJSON() throws {
        let people = CallPeople(tiles: [tile("Anna", meter: .sound), tile("Ben")], ownNames: ["Me Myself"])
        let readings = [
            SpeakerReading(time: 1.25, people: people, meetCode: "abc-defg-hij"),
            SpeakerReading(time: 2, people: nil, meetCode: nil),
            SpeakerReading(time: 4, people: nil, meetCode: nil, workspace: "Example Team"),
        ]
        for reading in readings {
            let data = try JSONEncoder().encode(reading)
            #expect(try JSONDecoder().decode(SpeakerReading.self, from: data) == reading)
        }
    }

    private func meetCode(_ codes: [(time: TimeInterval, code: String?)]) -> String? {
        SpeakerReading.meetCode(
            in: codes.map { SpeakerReading(time: $0.time, people: nil, meetCode: $0.code) })
    }

    @Test func callHasTheCodeWithTheMostTime() {
        let readings: [(TimeInterval, String?)] = [
            (0, "xyz-uvwx-rst"), (0.5, "xyz-uvwx-rst"), (1, "xyz-uvwx-rst"), (1.5, "abc-defg-hij"),
            (3, "abc-defg-hij"), (4.5, nil), (6, nil), (7.5, nil), (9, nil),
        ]
        #expect(meetCode(readings) == "abc-defg-hij")
    }

    @Test func gapBetweenReadingsCountsForAShortTime() {
        let readings: [(TimeInterval, String?)] = [
            (0, "xyz-uvwx-rst"), (600, "abc-defg-hij"), (601.5, "abc-defg-hij"), (603, nil),
        ]
        #expect(meetCode(readings) == "abc-defg-hij")
    }

    @Test func callWithoutCodesHasNone() {
        #expect(meetCode([]) == nil)
        #expect(meetCode([(0, nil), (1.5, nil)]) == nil)
        #expect(meetCode([(0, nil), (1.5, "abc-defg-hij")]) == "abc-defg-hij")
    }

    private func workspace(_ workspaces: [String?]) -> String? {
        SpeakerReading.workspace(
            in: workspaces.enumerated().map { index, workspace in
                SpeakerReading(time: TimeInterval(index * 2), people: nil, meetCode: nil, workspace: workspace)
            })
    }

    @Test func callHasTheWorkspaceWithTheMostTime() {
        #expect(workspace(["Example Team", "Acme", nil, nil, nil, "Acme"]) == "Acme")
        #expect(workspace([nil, "Example Team"]) == "Example Team")
        #expect(workspace([nil, nil]) == nil)
        #expect(workspace([]) == nil)
    }
}
