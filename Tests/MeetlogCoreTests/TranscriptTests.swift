import Foundation
import MeetlogCore
import Testing

@Suite struct TranscriptTests {
    let timeZone: TimeZone
    let start: Date

    init() throws {
        timeZone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        start = try Date("2026-12-25T03:02:15Z", strategy: .iso8601)
    }

    private func me(_ start: TimeInterval, _ end: TimeInterval, _ text: String) -> Segment {
        Segment(speaker: .me, start: start, end: end, text: text)
    }

    private func others(_ start: TimeInterval, _ end: TimeInterval, _ text: String) -> Segment {
        Segment(speaker: .others, start: start, end: end, text: text)
    }

    @Test func dropsEchoWithOtherCaseAndPunctuation() {
        let voice = others(10, 14, "Let's ship the release on Friday, okay?")
        let echo = me(10.3, 14.2, "lets ship the release on friday okay")
        #expect(Transcript.withoutEcho([voice, echo]) == [voice])
    }

    @Test func dropsEchoSpreadOverSeveralSegments() {
        let first = others(10, 12, "we should ship")
        let second = others(12, 14, "the release on Friday")
        let echo = me(10, 14, "we should ship the release on Friday")
        #expect(Transcript.withoutEcho([second, echo, first]) == [second, first])
    }

    @Test func dropsEchoAtSeventyPercentOnly() {
        let voice = others(0, 5, "one two three four five six seven")
        let atLimit = me(0, 5, "one two three four five six seven x y z")
        let belowLimit = me(0, 5, "one two three four five six w x y z")
        #expect(Transcript.withoutEcho([voice, atLimit, belowLimit]) == [voice, belowLimit])
    }

    @Test func dropsShortEchoWithTheSameWords() {
        let voices = [others(0, 1, "Sounds good."), others(1, 2, "Okay?")]
        let echoes = [me(0.2, 1.2, "sounds good"), me(1.1, 2.1, "Okay.")]
        #expect(Transcript.withoutEcho(voices + echoes) == voices)
    }

    @Test(arguments: [
        "Yes.", "Good.", "Okay, sounds.", "...",
    ])
    func keepsShortReplyWithOtherWords(text: String) {
        let segments = [others(0, 1, "Sounds good."), others(1, 2, "Okay, let me see."), me(1, 2, text)]
        #expect(Transcript.withoutEcho(segments) == segments)
    }

    @Test func keepsShortReplyMoreThanTwoSecondsAway() {
        let segments = [me(0, 1, "Okay."), others(3, 4, "Okay."), me(6, 7, "Okay.")]
        #expect(Transcript.withoutEcho(segments) == segments)
    }

    @Test func dropsEchoOfThreeWords() {
        let voice = others(0, 2, "that sounds good")
        #expect(Transcript.withoutEcho([voice, me(0, 2, "that sounds good")]) == [voice])
    }

    @Test func noteIsNotAnEchoAndNotSpeechOfTheOthers() {
        let note = Segment(speaker: .note, start: 0, end: 2, text: "that sounds good")
        let segments = [note, me(0, 2, "that sounds good")]
        #expect(Transcript.withoutEcho(segments) == segments)
    }

    @Test func keepsOverlappingReplyWithOtherWords() {
        let segments = [
            others(0, 5, "can you send the report today"),
            me(3, 6, "yes I will send it after lunch"),
        ]
        #expect(Transcript.withoutEcho(segments) == segments)
    }

    @Test func keepsSameWordsInOtherOrder() {
        let segments = [others(0, 5, "one two three four"), me(0, 5, "four three two one")]
        #expect(Transcript.withoutEcho(segments) == segments)
    }

    @Test func looksTwoSecondsAroundEachSide() {
        let voice = others(10, 12, "please open the document")
        let before = me(6, 8.5, "please open the document")
        let after = me(13.5, 15, "please open the document")
        let tooEarly = me(5, 7.5, "please open the document")
        let tooLate = me(14.5, 16, "please open the document")
        let kept = Transcript.withoutEcho([tooEarly, before, voice, after, tooLate])
        #expect(kept == [tooEarly, voice, tooLate])
    }

    @Test func findsLongSegmentThatStartedEarlier() {
        let long = others(0, 100, "this long talk ends with a clear summary")
        let short = others(20, 21, "okay")
        let echo = me(95, 100, "with a clear summary")
        #expect(Transcript.withoutEcho([long, short, echo]) == [long, short])
    }

    @Test func neverDropsOthers() {
        let segments = [others(0, 2, "the same three words"), others(0, 2, "the same three words")]
        #expect(Transcript.withoutEcho(segments) == segments)
    }

    @Test func staysFastForLongMeetings() {
        var segments: [Segment] = []
        for index in 0..<1500 {
            let offset = Double(index) * 5
            let text = (0..<15).map { "word\(index * 15 + $0)" }.joined(separator: " ")
            segments.append(others(offset, offset + 5, text))
            segments.append(me(offset + 0.2, offset + 5.2, text))
        }
        var kept: [Segment] = []
        let elapsed = ContinuousClock().measure {
            kept = Transcript.withoutEcho(segments)
        }
        #expect(kept.count == 1500)
        #expect(elapsed < .seconds(5))
    }

    @Test func writesSortedLines() {
        let segments = [
            others(65, 70, "Hello there"),
            me(0, 2, "Hi"),
        ]
        let text = Transcript.lines(segments, start: start, timeZone: timeZone)
        #expect(text == "[10:02:15] Me: Hi\n[10:03:20] Others: Hello there")
    }

    @Test func linesHaveTheNameOfTheSpeaker() {
        let segments = [
            Segment(speaker: .others, name: "Anna", start: 0, end: 2, text: "Can we ship it on Friday?"),
            me(4, 6, "Yes, I think so."),
            others(8, 9, "Great"),
        ]
        let text = Transcript.lines(segments, start: start, timeZone: timeZone)
        #expect(
            text == """
                [10:02:15] Anna: Can we ship it on Friday?
                [10:02:19] Me: Yes, I think so.
                [10:02:23] Others: Great
                """)
    }

    @Test func dropsEchoOfANamedSpeaker() {
        let voice = Segment(speaker: .others, name: "Anna", start: 0, end: 2, text: "that sounds good")
        #expect(Transcript.withoutEcho([voice, me(0, 2, "that sounds good")]) == [voice])
    }

    @Test func linesCrossMidnight() throws {
        let lateStart = try Date("2026-12-25T16:59:50Z", strategy: .iso8601)
        let text = Transcript.lines(
            [me(5, 6, "before"), others(15, 16, "after")], start: lateStart, timeZone: timeZone)
        #expect(text == "[23:59:55] Me: before\n[00:00:05] Others: after")
    }

    @Test func documentHasHeaderAndNoEcho() {
        let segments = [
            others(0, 3, "Good morning to everyone"),
            me(0.2, 3.1, "good morning to everyone"),
            me(5, 6, "Morning"),
        ]
        let info = RecordingInfo(appName: "Microsoft Teams", start: start)
        let text = Transcript.document(segments, info: info, title: nil, timeZone: timeZone)
        #expect(
            text == """
                Microsoft Teams, 2026-12-25 10:02

                [10:02:15] Others: Good morning to everyone
                [10:02:20] Me: Morning

                """)
    }

    @Test func documentWithoutSpeechIsHeaderOnly() {
        let info = RecordingInfo(appName: "Zoom", start: start)
        #expect(Transcript.document([], info: info, title: nil, timeZone: timeZone) == "Zoom, 2026-12-25 10:02\n")
    }

    @Test func documentHeaderHasTitleOnOneLine() {
        let info = RecordingInfo(appName: "Google Chrome", start: start)
        let text = Transcript.document([], info: info, title: "Q4: plan/review\r\npart 2", timeZone: timeZone)
        #expect(text == "Q4: plan/review part 2 (Google Chrome), 2026-12-25 10:02\n")
    }

    @Test func fileNameUsesTimeZone() {
        let info = RecordingInfo(appName: "Microsoft Teams", start: start)
        #expect(
            Transcript.fileName(info, title: nil, timeZone: timeZone) == "2026-12-25 10.02 Microsoft Teams.txt")
        #expect(Transcript.fileName(info, title: nil, timeZone: .gmt) == "2026-12-25 03.02 Microsoft Teams.txt")
    }

    @Test(arguments: [
        ("Review performance", "Review performance"),
        ("Họp đánh giá hiệu suất", "Họp đánh giá hiệu suất"),
        ("Q4: plan/review", "Q4- plan-review"),
        ("Plan\r\nreview\tnotes\u{0}", "Plan review notes"),
        ("..env review ", "env review"),
        ("...", "Zoom"),
    ])
    func fileNameHasSafeTitle(title: String, name: String) {
        let info = RecordingInfo(appName: "Zoom", start: start)
        #expect(Transcript.fileName(info, title: title, timeZone: timeZone) == "2026-12-25 10.02 \(name).txt")
    }

    @Test func fileNameCutsLongTitleBetweenCharacters() {
        let info = RecordingInfo(appName: "Zoom", start: start)
        let title = String(repeating: "ế", count: 100)
        let name = String(repeating: "ế", count: 66)
        #expect(Transcript.fileName(info, title: title, timeZone: timeZone) == "2026-12-25 10.02 \(name).txt")
    }
}
