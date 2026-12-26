import Foundation
import MeetlogCore
import Testing

@testable import MeetlogSearch

struct TranscriptDocumentTests {
    private let info = RecordingInfo(appName: "Zoom", start: Date(timeIntervalSince1970: 1_800_000_000))
    private let modification = Date(timeIntervalSince1970: 1_810_000_000)
    private let segments = [
        Segment(speaker: .me, start: 0, end: 1, text: "Hello."),
        Segment(speaker: .others, name: "Nora Lind", start: 2, end: 3, text: "Good morning."),
        Segment(speaker: .others, start: 4, end: 5, text: "Shall we start?"),
        Segment(speaker: .others, name: "Nora Lind", start: 6, end: 7, text: "Yes: now."),
    ]

    private func written(title: String?, copy: String = "", fileName: String? = nil) -> TranscriptDocument {
        let name = Transcript.fileName(info, title: title, timeZone: .gmt).dropLast(4) + copy
        return TranscriptDocument(
            contents: Transcript.document(segments, info: info, title: title, timeZone: .gmt),
            fileName: fileName ?? String(name),
            modification: modification,
            timeZone: .gmt)
    }

    @Test(arguments: [
        "Weekly", "Plan (core)", "Sales/Design: part 2, final", "Họp tuần", String(repeating: "long ", count: 60),
    ])
    func readsTheTitleAndDateThatMeetlogWrote(title: String) {
        for copy in ["", " 2", " 13"] {
            let document = written(title: title, copy: copy)

            #expect(document.title == title)
            #expect(document.date == info.start)
        }
    }

    @Test func transcriptWithoutAnEventHasTheNameOfTheApp() {
        #expect(written(title: nil).title == "Zoom")
        #expect(written(title: "...").title == "...")
        #expect(written(title: "").title == "Zoom")
        #expect(written(title: nil).date == info.start)
    }

    @Test(arguments: [
        "Budget talk", "2027-01-15 08.00 Budget talk", "2027-01-16 08.00 Weekly", "2027-01-15 08.00 Weekly b",
    ])
    func renamedFileHasItsFileNameAndModificationDate(fileName: String) {
        let document = written(title: "Weekly", fileName: fileName)

        #expect(document.title == fileName)
        #expect(document.date == modification)
    }

    @Test(arguments: ["", "\n\n", "Just a note", "a, b", "x, 2027-01-15 08:00", "\r\nNote\r\n"])
    func handWrittenFileKeepsItsText(contents: String) {
        let document = TranscriptDocument(
            contents: contents, fileName: "Notes", modification: modification, timeZone: .gmt)

        #expect(document.title == "Notes")
        #expect(document.date == modification)
        #expect(document.spokenText == contents)
        #expect(document.speakerNames.isEmpty)
    }

    @Test func spokenTextLeavesOutTimesAndLabelsButKeepsNames() {
        let document = written(title: "Weekly")

        #expect(document.speakerNames == ["Nora Lind"])
        #expect(
            document.spokenText
                == "Hello.\nNora Lind: Good morning.\nShall we start?\nNora Lind: Yes: now.\n")
    }

    @Test func noteIsNotASpeaker() {
        let contents = """
            [08:00:00] Note: Not recorded until 08:00:20 because of sound from "Talk: part 2 - YouTube".
            [08:00:21] Nora Lind: Good morning.
            """
        let document = TranscriptDocument(
            contents: contents, fileName: "Notes", modification: modification, timeZone: .gmt)

        #expect(document.speakerNames == ["Nora Lind"])
        #expect(
            document.spokenText == """
                Not recorded until 08:00:20 because of sound from "Talk: part 2 - YouTube".
                Nora Lind: Good morning.
                """)
    }

    @Test func rangeOfSpokenTextPointsAtTheSameWordsInTheFile() {
        let contents = "Họp 🎉 (Zoom), 2027-01-15 08:00\n\n[08:00:00] Me: Chào 🎉 bạn\nplain\n[08:00:02] Åsa: ça va"
        let document = TranscriptDocument(
            contents: contents, fileName: "2027-01-15 08.00 Họp 🎉", modification: modification, timeZone: .gmt)
        #expect(document.title == "Họp 🎉")

        for word in ["Chào", "🎉 bạn", "bạn", "plain", "Åsa", "va"] {
            let range = document.range(ofSpoken: (document.spokenText as NSString).range(of: word))
            #expect((contents as NSString).substring(with: range) == word)
        }
    }

    @Test func controlCharactersBecomeSpaces() {
        let document = TranscriptDocument(
            contents: "a\u{0}b\u{2}c\u{3}\td", fileName: "Notes", modification: modification, timeZone: .gmt)

        #expect(document.spokenText == "a b c \td")
    }
}
