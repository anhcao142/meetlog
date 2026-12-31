import EventKit
import Foundation
import MeetlogCore

enum MeetingCalendar {
    static func requestAccess() async {
        do {
            _ = try await EKEventStore().requestFullAccessToEvents()
        } catch {
            logger.error("Calendar access was not requested: \(error, privacy: .public)")
        }
    }

    @concurrent static func event(for info: RecordingInfo, end: Date, meetCode: String?) async -> CalendarEvent? {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        guard end >= info.start else { return nil }
        let store = EKEventStore()
        let predicate = store.predicateForEvents(
            withStart: info.start - CalendarEvent.margin, end: end + CalendarEvent.margin, calendars: nil)
        let events = store.events(matching: predicate).compactMap(calendarEvent)
        return CalendarEvent.event(for: info, end: end, meetCode: meetCode, among: events)
    }

    private static func calendarEvent(_ event: EKEvent) -> CalendarEvent? {
        let attendees = event.attendees ?? []
        let isDeclined = attendees.contains { $0.isCurrentUser && $0.participantStatus == .declined }
        if event.isAllDay || event.status == .canceled || isDeclined { return nil }
        guard let title = event.title, let start = event.startDate, let end = event.endDate else { return nil }
        let isOrganizedByOther = event.organizer.map { !$0.isCurrentUser } ?? false
        let linkText = [event.url?.absoluteString, event.location, event.notes].compactMap(\.self)
        let accountTitles = [event.calendar?.source?.title, event.calendar?.title].compactMap(\.self)
        let people = [attendees.first(where: \.isCurrentUser), event.organizer].compactMap(\.self)
        let accountDomains = accountTitles.compactMap(EmailAddress.domain(of:))
        let peopleDomains = people.compactMap { EmailAddress.domain(ofMailto: $0.url) }
        return CalendarEvent(
            title: title,
            start: start,
            end: end,
            linkText: linkText.joined(separator: "\n"),
            hasOtherPeople: isOrganizedByOther || attendees.contains { !$0.isCurrentUser },
            emailDomains: accountDomains + peopleDomains)
    }
}
