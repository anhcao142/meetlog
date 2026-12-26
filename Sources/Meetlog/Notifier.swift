import UserNotifications
import os

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private static let recordingID = "recording"
    private static let problemID = "problem"

    private let center = UNUserNotificationCenter.current()
    private let onClick: @MainActor () -> Void

    init(onClick: @escaping @MainActor () -> Void) {
        self.onClick = onClick
    }

    func requestAccess() async {
        do {
            _ = try await center.requestAuthorization(options: .alert)
        } catch {
            let failure = error as NSError
            logger.error(
                "Notifications were not allowed: \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
        }
    }

    func announceRecording(callName: String) {
        send(Self.recordingID, title: "Meetlog is taking notes on", body: callName)
    }

    func removeRecording() {
        center.removeDeliveredNotifications(withIdentifiers: [Self.recordingID])
    }

    func announceProblem() {
        send(
            Self.problemID, title: "Meetlog needs your attention", body: "Please open the Meetlog menu to see why.")
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        await onClick()
    }

    private func send(_ id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { error in
            guard let failure = error as NSError? else { return }
            logger.error(
                "Notification was not sent: \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
        }
    }
}
