import Foundation

public struct CalendarEvent: Sendable {
    public static let margin: TimeInterval = 10 * 60
    private static let linksByNativeApp = [
        "Microsoft Teams": ["teams.microsoft.com", "teams.live.com"],
        "Zoom": ["zoom.us"],
        "Slack": ["app.slack.com/huddle"],
    ]
    private static let allLinks = linksByNativeApp.values.flatMap(\.self) + ["meet.google.com"]

    let title: String
    let start: Date
    let end: Date
    let linkText: String
    let hasOtherPeople: Bool

    public init(title: String, start: Date, end: Date, linkText: String, hasOtherPeople: Bool) {
        self.title = title
        self.start = start
        self.end = end
        self.linkText = linkText
        self.hasOtherPeople = hasOtherPeople
    }

    public static func title(for info: RecordingInfo, end: Date, among events: [CalendarEvent]) -> String? {
        let appLinks = linksByNativeApp[info.appName] ?? allLinks
        var candidates: [(title: String, rank: (Int, TimeInterval, TimeInterval))] = []
        for event in events where event.hasTitle && event.isNear(info.start, end) {
            guard let group = event.group(appLinks: appLinks) else { continue }
            let overlap = max(0, event.overlap(info.start, end, margin: 0))
            let startDistance = abs(event.start.timeIntervalSince(info.start))
            candidates.append((event.title, (group, -overlap, startDistance)))
        }
        return candidates.min { $0.rank < $1.rank }?.title
    }

    private var hasTitle: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func isNear(_ recordingStart: Date, _ recordingEnd: Date) -> Bool {
        let eventDuration = end.timeIntervalSince(start) + 2 * Self.margin
        let shorterDuration = min(eventDuration, recordingEnd.timeIntervalSince(recordingStart))
        let overlap = overlap(recordingStart, recordingEnd, margin: Self.margin)
        return overlap > 0 && overlap * 2 >= shorterDuration
    }

    private func overlap(_ recordingStart: Date, _ recordingEnd: Date, margin: TimeInterval) -> TimeInterval {
        min(end + margin, recordingEnd).timeIntervalSince(max(start - margin, recordingStart))
    }

    private func group(appLinks: [String]) -> Int? {
        if hasLink(in: appLinks) { return 0 }
        if hasLink(in: Self.allLinks) { return nil }
        return hasOtherPeople ? 1 : 2
    }

    private func hasLink(in links: [String]) -> Bool {
        let text = linkText.lowercased()
        return links.contains { text.contains($0) }
    }
}
