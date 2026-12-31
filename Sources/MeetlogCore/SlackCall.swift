import Foundation

public struct SlackCall {
    private static let appName = "Slack"

    private struct DirectMessage: Hashable {
        let name: String
        let workspace: String
    }

    private var seenDirectMessages: Set<DirectMessage> = []

    public init() {}

    public mutating func reading(of titles: [String], at time: TimeInterval) -> SpeakerReading {
        let windows = titles.compactMap(SlackTitle.init)
        for window in windows {
            if let name = window.directMessageName {
                seenDirectMessages.insert(DirectMessage(name: name, workspace: window.workspace))
            }
        }
        // The window of a call with one person has the name as its page, without "(DM)".
        let callWindows = windows.filter { window in
            let directMessage = DirectMessage(name: window.page, workspace: window.workspace)
            return !window.isMain && seenDirectMessages.contains(directMessage)
        }
        let names = Set(callWindows.map(\.page))
        let workspaces = Set(titles.compactMap(SlackTitle.workspace))
        return SpeakerReading(
            time: time,
            people: names.isEmpty ? nil : CallPeople(otherNames: names),
            meetCode: nil,
            workspace: workspaces.count == 1 ? workspaces.first : nil)
    }

    public static func title(
        for info: RecordingInfo, event: CalendarEvent?, eventTitle: String?, readings: [SpeakerReading]
    ) -> String? {
        guard info.appName == appName, let name = SpeakerNames.onlyOtherName(in: readings) else { return eventTitle }
        if let event, let eventTitle, event.isMeeting(in: info.appName) { return eventTitle }
        return name
    }
}
