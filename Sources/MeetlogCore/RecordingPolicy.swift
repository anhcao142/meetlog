import Foundation

public struct AppActivity: Sendable, Equatable {
    public let app: MeetingApp
    public let usesMic: Bool
    public let playsSound: Bool

    public init(app: MeetingApp, usesMic: Bool, playsSound: Bool) {
        self.app = app
        self.usesMic = usesMic
        self.playsSound = playsSound
    }
}

/// Decides when to start and stop recording from meeting app microphone and sound activity.
/// Tracks one recorded call at a time, lets a muted call continue while sound plays, and keeps
/// user-stopped calls from restarting until they end.
public struct RecordingPolicy: Sendable {
    public enum Action: Sendable, Equatable {
        case start(MeetingApp)
        case stop
    }

    public static let quietLimit: TimeInterval = 10
    public static let listenOnlyLimit: TimeInterval = 1800

    private var recordedCall: Call?
    private var heldCalls: [Call] = []
    private var otherAppWaitingSince: Date?

    public init() {}

    public var recordingApp: MeetingApp? { recordedCall?.app }

    /// The next time a pending timeout or handoff can change state, when the caller should call update again.
    public var nextCheck: Date? {
        let checks = [recordingCheck] + heldCalls.map(\.endTime)
        return checks.compactMap { $0 }.min()
    }

    private var recordingCheck: Date? {
        guard let recordedCall else { return otherAppWaitingSince }
        return otherAppWaitingSince == nil ? recordedCall.endTime : recordedCall.takeoverTime
    }

    public mutating func update(_ activities: [AppActivity], now: Date) -> Action? {
        let wasRecording = recordedCall != nil
        recordedCall = recordedCall?.continued(by: activities, now: now)
        heldCalls = heldCalls.compactMap { $0.continued(by: activities, now: now) }

        let trackedApps = heldCalls.map(\.app) + [recordingApp].compactMap { $0 }
        let nextApp = activities.first { $0.usesMic && !trackedApps.contains($0.app) }?.app
        otherAppWaitingSince = nextApp == nil ? nil : now

        if recordedCall != nil {
            guard let recordingCheck, now >= recordingCheck else { return nil }
            recordedCall = nil
        }
        if wasRecording { return .stop }
        guard let nextApp else { return nil }
        recordedCall = Call(app: nextApp)
        otherAppWaitingSince = nil
        return .start(nextApp)
    }

    public mutating func stopByUser() {
        guard let recordedCall else { return }
        heldCalls.append(recordedCall)
        self.recordedCall = nil
    }

    /// Ends the active recording before sleep while keeping user-stopped calls held so they do not
    /// start recording again after wake.
    public mutating func stopForSleep() {
        recordedCall = nil
        otherAppWaitingSince = nil
    }
}

private struct Call: Sendable {
    let app: MeetingApp
    var micReleasedAt: Date?
    var quietSince: Date?

    var endTime: Date? {
        if let quietSince {
            return quietSince + RecordingPolicy.quietLimit
        }
        return micReleasedAt.map { $0 + RecordingPolicy.listenOnlyLimit }
    }

    var takeoverTime: Date? {
        micReleasedAt.map { $0 + RecordingPolicy.quietLimit }
    }

    func continued(by activities: [AppActivity], now: Date) -> Call? {
        if isOver(at: now) { return nil }
        let activity = activities.first { $0.app == app }
        let usesMic = activity?.usesMic ?? false
        let playsSound = activity?.playsSound ?? false

        var call = self
        call.micReleasedAt = usesMic ? nil : (micReleasedAt ?? now)
        call.quietSince = usesMic || playsSound ? nil : (quietSince ?? now)
        return call.isOver(at: now) ? nil : call
    }

    private func isOver(at now: Date) -> Bool {
        guard let endTime else { return false }
        return now >= endTime
    }
}
