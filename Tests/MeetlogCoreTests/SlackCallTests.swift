import Foundation
import MeetlogCore
import Testing

@Suite struct SlackCallTests {
    private func readings(_ titleSets: [[String]]) -> [SpeakerReading] {
        var call = SlackCall()
        return titleSets.enumerated().map { index, titles in
            call.reading(of: titles, at: TimeInterval(index * 2))
        }
    }

    private func names(_ readings: [SpeakerReading]) -> [Set<String>?] {
        readings.map(\.people?.otherNames)
    }

    private func nameOfOthers(_ readings: [SpeakerReading]) -> String? {
        let segment = Segment(speaker: .others, start: 5, end: 7, text: "Can we ship it?")
        return SpeakerNames.named([segment], readings: readings).first?.name
    }

    @Test func otherPersonOfACallHasAName() {
        let readings = readings([
            ["Jane Doe (DM) - Example Team - 5 new items - Slack"],
            ["* Jane Doe (DM) - Example Team - 5 new items - Slack [Main] 🏠", "- Example Team - Slack"],
            ["* Jane Doe (DM) - Example Team - 5 new items - Slack [Main] 🏠🔊", "Jane Doe - Example Team - Slack"],
            ["plans (Channel) - Acme - Slack [Main] 🏠🔊", "Jane Doe - Example Team - 1 new item - Slack 🔊"],
            ["plans (Channel) - Acme - Slack [Main] 🏠", "Jane Doe - Example Team - Slack"],
            ["plans (Channel) - Acme - Slack [Main] 🏠", ""],
        ])

        #expect(names(readings) == [nil, nil, ["Jane Doe"], ["Jane Doe"], ["Jane Doe"], nil])
        #expect(readings.allSatisfy { $0.people?.ownNames.isEmpty != false && $0.people?.activeSpeaker == nil })
        #expect(
            readings.map(\.workspace) == ["Example Team", nil, "Example Team", "Example Team", "Example Team", nil])
        #expect(nameOfOthers(readings) == "Jane Doe")
    }

    @Test func channelOfACallIsNoPerson() {
        let call = ["plans (Channel) - Example Team - Slack [Main] 🏠", "plans - Example Team - Slack"]
        let readings = readings([
            ["Jane Doe (DM) - Example Team - Slack"], ["plans (Channel) - Example Team - Slack"], call, call, call,
        ])

        #expect(names(readings) == [nil, nil, nil, nil, nil])
        #expect(nameOfOthers(readings) == nil)
    }

    @Test func groupChatIsNoPerson() {
        let titles = [
            "Jane Doe, Sam Roe (DM) - Example Team - Slack [Main] 🏠", "Jane Doe, Sam Roe - Example Team - Slack",
        ]
        let readings = readings(Array(repeating: titles, count: 5))

        #expect(names(readings) == [nil, nil, nil, nil, nil])
        #expect(nameOfOthers(readings) == nil)
    }

    @Test func nameStartsWhenTheDirectMessageIsSeen() {
        let call = "Jane Doe - Example Team - Slack"
        let readings = readings([
            [call], ["! Jane Doe (DM) - Example Team - Slack [Main] 🏠", call], [call],
        ])

        #expect(names(readings) == [nil, ["Jane Doe"], ["Jane Doe"]])
    }

    @Test(arguments: [
        "Jane Doe (DM) - Acme - Slack [Main] 🏠",
        "Jane (DM) - Example Team - Slack [Main] 🏠",
        "Jane Doe (Channel) - Example Team - Slack [Main] 🏠",
        "Jane Doe - Example Team - Slack [Main] 🏠",
    ])
    func otherChatGivesNoName(title: String) {
        let titles = [title, "Jane Doe - Example Team - Slack"]
        #expect(names(readings([titles, titles])) == [nil, nil])
    }

    @Test func mainWindowIsNoCall() {
        let titles = [
            "Jane Doe (DM) - Example Team - Slack", "Jane Doe - Example Team - Slack [Main] 🏠",
        ]
        #expect(names(readings([titles])) == [nil])
    }

    @Test func twoNamesInARecordingGiveNoName() {
        let jane = ["Jane Doe (DM) - Example Team - Slack [Main] 🏠", "Jane Doe - Example Team - Slack"]
        let sam = ["Sam Roe (DM) - Example Team - Slack [Main] 🏠", "Sam Roe - Example Team - Slack"]

        #expect(nameOfOthers(readings([jane, jane, jane, jane, jane])) == "Jane Doe")
        #expect(nameOfOthers(readings([jane, jane, jane, jane, sam])) == nil)
        #expect(nameOfOthers(readings([jane + sam, jane + sam, jane + sam, jane + sam])) == nil)
    }
}
