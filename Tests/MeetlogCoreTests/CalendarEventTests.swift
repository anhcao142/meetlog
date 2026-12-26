import Foundation
import MeetlogCore
import Testing

@Suite struct CalendarEventTests {
    private let teamsLink = "https://teams.microsoft.com/l/meetup-join/19%3ameeting"
    private let zoomLink = "https://us02web.zoom.us/j/123456789"
    private let meetLink = "https://meet.google.com/abc-defg-hij"
    private let otherMeetLink = "https://meet.google.com/XYZ-uvwx-rst?authuser=0"
    private let twoOClock = Date(timeIntervalSince1970: 1_798_207_200)

    private func minute(_ minutes: Double) -> Date { twoOClock + minutes * 60 }

    private func event(
        _ title: String, _ start: Double, _ end: Double, link: String = "", hasOtherPeople: Bool = false
    ) -> CalendarEvent {
        CalendarEvent(
            title: title, start: minute(start), end: minute(end), linkText: link,
            hasOtherPeople: hasOtherPeople, emailDomains: [])
    }

    private func title(
        _ appName: String, from start: Double, to end: Double, meetCode: String? = nil, among events: [CalendarEvent]
    ) -> String? {
        let info = RecordingInfo(appName: appName, start: minute(start))
        return CalendarEvent.event(for: info, end: minute(end), meetCode: meetCode, among: events)?.title
    }

    @Test func findsMeetingJoinedTwoMinutesEarly() {
        let events = [event("Review performance", 0, 30)]
        #expect(title("Google Chrome", from: -2, to: 31, among: events) == "Review performance")
    }

    @Test func separatesMeetingsBackToBack() {
        let events = [event("First", 0, 30), event("Second", 30, 60)]
        #expect(title("Zoom", from: -1, to: 29, among: events) == "First")
        #expect(title("Zoom", from: 29, to: 58, among: events) == "Second")
    }

    @Test func prefersMeetingAboutToStartToOneAboutToEnd() {
        let events = [event("First", -30, 0), event("Second", 0, 30)]
        #expect(title("Zoom", from: -2, to: 28, among: events) == "Second")
    }

    @Test func prefersShortMeetingWithLinkToFocusTime() {
        let events = [event("Focus time", -60, 180), event("Standup", 0, 15, link: zoomLink)]
        #expect(title("Zoom", from: 0, to: 25, among: events) == "Standup")
    }

    @Test func prefersOtherPeopleToFocusTime() {
        let events = [event("Focus time", -60, 180), event("Standup", 0, 15, hasOtherPeople: true)]
        #expect(title("Zoom", from: 0, to: 25, among: events) == "Standup")
    }

    @Test func prefersFittingLinkToOtherPeople() {
        let events = [event("Lunch", 0, 30, hasOtherPeople: true), event("Interview", 0, 30, link: zoomLink)]
        #expect(title("Zoom", from: 0, to: 30, among: events) == "Interview")
    }

    @Test func ignoresTeamsMeetingDuringSlackHuddle() {
        let events = [event("Planning", 0, 30, link: teamsLink, hasOtherPeople: true)]
        #expect(title("Slack", from: 5, to: 25, among: events) == nil)
    }

    @Test(arguments: ["Google Chrome", "Arc", "Firefox"])
    func opensEveryLinkInBrowser(appName: String) {
        for link in [teamsLink, zoomLink, meetLink, "https://app.slack.com/huddle/T1/C1"] {
            #expect(title(appName, from: 0, to: 30, among: [event("Planning", 0, 30, link: link)]) == "Planning")
        }
    }

    @Test(arguments: [
        ("https://teams.microsoft.com/meet/1", "Microsoft Teams"),
        ("https://TEAMS.live.com/meet/1", "Microsoft Teams"),
        ("https://zoom.us/j/1", "Zoom"),
        ("https://app.slack.com/huddle/T1/C1", "Slack"),
        ("https://meet.google.com/abc", nil),
    ])
    func opensLinkOnlyInItsOwnApp(link: String, owner: String?) {
        for appName in ["Microsoft Teams", "Zoom", "Slack"] {
            let expected = appName == owner ? "Planning" : nil
            #expect(title(appName, from: 0, to: 30, among: [event("Planning", 0, 30, link: link)]) == expected)
        }
    }

    @Test func keepsEventWithSeveralLinksWhenOneFits() {
        let events = [event("Planning", 0, 30, link: "\(teamsLink)\n\(zoomLink)")]
        #expect(title("Zoom", from: 0, to: 30, among: events) == "Planning")
        #expect(title("Slack", from: 0, to: 30, among: events) == nil)
    }

    @Test func picksFittingLinkAmongMeetingsAtTheSameTime() {
        let events = [
            event("Planning", 0, 30, link: teamsLink, hasOtherPeople: true),
            event("Interview", 0, 30, link: zoomLink, hasOtherPeople: true),
        ]
        #expect(title("Zoom", from: 0, to: 30, among: events) == "Interview")
        #expect(title("Microsoft Teams", from: 0, to: 30, among: events) == "Planning")
    }

    @Test func findsMeetingThatStartsLateAndRunsOver() {
        let events = [event("Retro", 0, 30)]
        #expect(title("Zoom", from: 10, to: 50, among: events) == "Retro")
    }

    @Test func prefersLongestOverlapThenNearestStart() {
        let short = event("Short", 0, 20)
        let long = event("Long", 0, 30)
        #expect(title("Zoom", from: 0, to: 30, among: [short, long]) == "Long")

        let early = event("Early", -30, 30)
        #expect(title("Zoom", from: 0, to: 30, among: [early, long]) == "Long")
    }

    @Test(arguments: [(30.0, 50.0), (28.0, 50.0)])
    func prefersMeetingOfTheCallToEarlierLink(start: Double, end: Double) {
        let events = [
            event("Standup", 0, 30, link: zoomLink),
            event("1:1 with Alice", 30, 60, hasOtherPeople: true),
        ]
        #expect(title("Zoom", from: start, to: end, among: events) == "1:1 with Alice")
    }

    @Test func prefersMeetingOfTheCallToLaterLink() {
        let events = [
            event("1:1 with Alice", 0, 30, hasOtherPeople: true),
            event("Standup", 30, 60, link: zoomLink),
        ]
        #expect(title("Zoom", from: 10, to: 30, among: events) == "1:1 with Alice")
    }

    @Test func findsOnlyEventWhenTheCallEndsBeforeIt() {
        #expect(title("Zoom", from: -9, to: -1, among: [event("Planning", 0, 30)]) == "Planning")
    }

    @Test func coversAtLeastHalfOfTheShorterTime() {
        let events = [event("Planning", 0, 40)]
        #expect(title("Zoom", from: 40, to: 60, among: events) == "Planning")
        #expect(title("Zoom", from: 41, to: 61, among: events) == nil)
    }

    @Test func findsNothingWhenNoEventIsNear() {
        let events = [event("Morning", -240, -210), event("Evening", 240, 270)]
        #expect(title("Zoom", from: 0, to: 30, among: events) == nil)
        #expect(title("Zoom", from: 0, to: 30, among: []) == nil)
    }

    @Test func ignoresEmptyTitle() {
        let untitled = event(" \n", 0, 30, link: zoomLink)
        #expect(title("Zoom", from: 0, to: 30, among: [untitled]) == nil)
        #expect(title("Zoom", from: 0, to: 30, among: [untitled, event("Planning", 0, 30)]) == "Planning")
    }

    @Test func prefersTheCodeOfTheCallAmongMeetingsAtTheSameTime() {
        let planning = event("Planning", 0, 30, link: meetLink, hasOtherPeople: true)
        let interview = event("Interview", 0, 30, link: otherMeetLink, hasOtherPeople: true)
        for events in [[planning, interview], [interview, planning]] {
            #expect(title("Google Chrome", from: 0, to: 30, meetCode: "abc-defg-hij", among: events) == "Planning")
            #expect(title("Google Chrome", from: 0, to: 30, meetCode: "xyz-uvwx-rst", among: events) == "Interview")
        }
    }

    @Test func leavesOutTheCodeOfAnotherCall() {
        let interview = event("Interview", 0, 30, link: otherMeetLink, hasOtherPeople: true)
        let events = [interview, event("Focus time", -60, 180)]
        #expect(title("Google Chrome", from: 0, to: 30, meetCode: "abc-defg-hij", among: [interview]) == nil)
        #expect(title("Google Chrome", from: 0, to: 30, meetCode: "abc-defg-hij", among: events) == "Focus time")
    }

    @Test func findsTheCodeOfTheCallInAnEventThatCoversLittle() {
        let events = [
            event("Planning", 0, 60, hasOtherPeople: true),
            event("Standup", -20, -5, link: meetLink),
        ]
        #expect(title("Google Chrome", from: 0, to: 60, meetCode: "abc-defg-hij", among: events) == "Standup")
        #expect(title("Google Chrome", from: 0, to: 60, among: events) == "Planning")
    }

    @Test func ranksEventsWithTheSameCode() {
        let events = [event("First", 0, 30, link: meetLink), event("Second", 30, 60, link: meetLink)]
        #expect(title("Google Chrome", from: -1, to: 29, meetCode: "abc-defg-hij", among: events) == "First")
        #expect(title("Google Chrome", from: 29, to: 58, meetCode: "abc-defg-hij", among: events) == "Second")
    }

    @Test func keepsAnEventWithSeveralCodesWhenOneFits() {
        let events = [event("Planning", 0, 30, link: "\(otherMeetLink)\n\(meetLink)")]
        #expect(title("Google Chrome", from: 0, to: 30, meetCode: "abc-defg-hij", among: events) == "Planning")
    }

    @Test(arguments: ["", "https://meet.google.com/lookup/planning", "https://us02web.zoom.us/j/123456789"])
    func ranksEventsWithoutCodeAsBefore(link: String) {
        let events = [event("Planning", 0, 30, link: link, hasOtherPeople: true), event("Focus time", -60, 180)]
        for meetCode in [nil, "abc-defg-hij"] {
            #expect(title("Google Chrome", from: 0, to: 30, meetCode: meetCode, among: events) == "Planning")
            #expect(title("Google Chrome", from: 31, to: 91, meetCode: meetCode, among: [events[0]]) == nil)
        }
    }

    @Test func ranksEveryCodeAsBeforeWhenTheCallHasNone() {
        let events = [
            event("Planning", 0, 20, link: meetLink),
            event("Interview", 0, 30, link: otherMeetLink),
        ]
        #expect(title("Google Chrome", from: 0, to: 30, among: events) == "Interview")
    }
}
