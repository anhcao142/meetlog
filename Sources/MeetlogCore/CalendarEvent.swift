import Foundation

public struct CalendarEvent: Sendable {
    public static let margin: TimeInterval = 10 * 60
    private static let linksByNativeApp = [
        "Microsoft Teams": ["teams.microsoft.com", "teams.live.com"],
        "Zoom": ["zoom.us"],
        "Slack": ["app.slack.com/huddle"],
    ]
    private static let allLinks = linksByNativeApp.values.flatMap(\.self) + ["meet.google.com"]

    public let title: String
    let start: Date
    let end: Date
    let linkText: String
    let hasOtherPeople: Bool
    let emailDomains: [String]

    public init(
        title: String, start: Date, end: Date, linkText: String, hasOtherPeople: Bool, emailDomains: [String]
    ) {
        self.title = title
        self.start = start
        self.end = end
        self.linkText = linkText
        self.hasOtherPeople = hasOtherPeople
        self.emailDomains = emailDomains
    }

    public static func event(
        for info: RecordingInfo, end: Date, meetCode: String?, among events: [CalendarEvent]
    ) -> CalendarEvent? {
        let appLinks = appLinks(for: info.appName)
        var candidates: [(event: CalendarEvent, rank: (Int, Int, Int, TimeInterval, TimeInterval))] = []
        for event in events where event.hasTitle {
            guard let codeGroup = event.codeGroup(meetCode: meetCode) else { continue }
            guard codeGroup == 0 || event.coversHalf(info.start, end, margin: margin) else { continue }
            guard let linkGroup = event.linkGroup(appLinks: appLinks) else { continue }
            let timeGroup = event.coversHalf(info.start, end, margin: 0) ? 0 : 1
            let overlap = max(0, event.overlap(info.start, end, margin: 0))
            let startDistance = abs(event.start.timeIntervalSince(info.start))
            candidates.append((event, (codeGroup, timeGroup, linkGroup, -overlap, startDistance)))
        }
        return candidates.min { $0.rank < $1.rank }?.event
    }

    public func isMeeting(in appName: String) -> Bool {
        hasOtherPeople || hasLink(in: Self.appLinks(for: appName))
    }

    private static func appLinks(for appName: String) -> [String] {
        linksByNativeApp[appName] ?? allLinks
    }

    private var hasTitle: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func coversHalf(_ recordingStart: Date, _ recordingEnd: Date, margin: TimeInterval) -> Bool {
        let eventDuration = end.timeIntervalSince(start) + 2 * margin
        let shorterDuration = min(eventDuration, recordingEnd.timeIntervalSince(recordingStart))
        let overlap = overlap(recordingStart, recordingEnd, margin: margin)
        return overlap > 0 && overlap * 2 >= shorterDuration
    }

    private func overlap(_ recordingStart: Date, _ recordingEnd: Date, margin: TimeInterval) -> TimeInterval {
        min(end + margin, recordingEnd).timeIntervalSince(max(start - margin, recordingStart))
    }

    private func codeGroup(meetCode: String?) -> Int? {
        let eventCodes = MeetPage.codes(in: linkText)
        guard let meetCode, !eventCodes.isEmpty else { return 1 }
        return eventCodes.contains(meetCode) ? 0 : nil
    }

    private func linkGroup(appLinks: [String]) -> Int? {
        if hasLink(in: appLinks) { return 0 }
        if hasLink(in: Self.allLinks) { return nil }
        return hasOtherPeople ? 1 : 2
    }

    private func hasLink(in links: [String]) -> Bool {
        let text = linkText.lowercased()
        return links.contains { text.contains($0) }
    }
}
