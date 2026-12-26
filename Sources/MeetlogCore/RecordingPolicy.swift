import Foundation

public struct AppActivity: Sendable, Equatable {
    public let app: MeetingApp
    public let usesMic: Bool
    public let playsSound: Bool
    public let isInCall: Bool

    public init(app: MeetingApp, usesMic: Bool, playsSound: Bool, isInCall: Bool) {
        self.app = app
        self.usesMic = usesMic
        self.playsSound = playsSound
        self.isInCall = isInCall
    }
}

/// Decides when to start and stop recording from meeting app microphone, sound and call activity.
/// Tracks one recorded call at a time, lets a muted call continue while sound plays, and keeps
/// user-stopped calls from restarting until they end.
public struct RecordingPolicy: Sendable {
    public enum Action: Sendable, Equatable {
        case start(MeetingApp)
        case stop
    }

    public static let quietLimit: TimeInterval = 10
    public static let listenOnlyLimit: TimeInterval = 1800
    // macOS sends no public notification when an app starts or ends a call.
    static let markerCheckInterval: TimeInterval = 5

    private var recordedCall: Call?
    private var heldCalls: [Call] = []
    private var waitingApp: WaitingApp?
    private var markerCheck: Date?

    public init() {}

    public var recordingApp: MeetingApp? { recordedCall?.app }

    /// The next time a pending timeout or handoff can change state, when the caller should call update again.
    public var nextCheck: Date? {
        let checks = [recordingCheck, markerCheck] + heldCalls.map(\.endTime)
        return checks.compactMap { $0 }.min()
    }

    private var recordingCheck: Date? {
        guard let recordedCall else { return waitingApp?.since }
        guard let waitingApp else { return recordedCall.endTime }
        // An app that only listens may be playing a short sound, which must not cut off a muted call.
        return waitingApp.usesMic ? recordedCall.takeoverTime : recordedCall.endTime
    }

    public mutating func update(_ activities: [AppActivity], now: Date) -> Action? {
        let wasRecording = recordedCall != nil
        recordedCall = recordedCall?.continued(by: activities, now: now)
        heldCalls = heldCalls.compactMap { $0.continued(by: activities, now: now) }

        let trackedApps = heldCalls.map(\.app) + [recordingApp].compactMap { $0 }
        let otherActivities = activities.filter { !trackedApps.contains($0.app) }
        let next = otherActivities.first(where: \.usesMic) ?? otherActivities.first(where: \.isListeningToCall)
        waitingApp = next.map { WaitingApp(usesMic: $0.usesMic, since: now) }
        defer { markerCheck = needsMarker(otherActivities) ? now + Self.markerCheckInterval : nil }

        if recordedCall != nil {
            guard let recordingCheck, now >= recordingCheck else { return nil }
            recordedCall = nil
        }
        if wasRecording { return .stop }
        guard let next else { return nil }
        recordedCall = Call(app: next.app).continued(by: activities, now: now)
        waitingApp = nil
        return .start(next.app)
    }

    private func needsMarker(_ otherActivities: [AppActivity]) -> Bool {
        let calls = heldCalls + [recordedCall].compactMap { $0 }
        return calls.contains(where: \.needsMarker) || otherActivities.contains(where: \.needsMarker)
    }

    public mutating func stopByUser() {
        guard let recordedCall else { return }
        heldCalls.append(recordedCall.held())
        self.recordedCall = nil
    }

    /// Ends the active recording before sleep while keeping user-stopped calls held so they do not
    /// start recording again after wake.
    public mutating func stopForSleep() {
        recordedCall = nil
        waitingApp = nil
        markerCheck = nil
    }
}

extension AppActivity {
    fileprivate var isListeningToCall: Bool { isInCall && playsSound }
    fileprivate var needsMarker: Bool { app.hasCallMarker && playsSound && !usesMic }
}

private struct WaitingApp: Sendable {
    let usesMic: Bool
    let since: Date
}

private struct Call: Sendable {
    let app: MeetingApp
    var micReleasedAt: Date?
    var quietSince: Date?
    var hadMarker = false
    var callLeftAt: Date?
    var isHeld = false

    var needsMarker: Bool {
        let isMarkerSettled = hadMarker && micReleasedAt == nil
        return app.hasCallMarker && !isMarkerSettled
    }

    var endTime: Date? {
        if let endingSince = [quietSince, callLeftAt].compactMap({ $0 }).min() {
            return endingSince + RecordingPolicy.quietLimit
        }
        guard !hadMarker else { return nil }
        return micReleasedAt.map { $0 + RecordingPolicy.listenOnlyLimit }
    }

    var takeoverTime: Date? {
        micReleasedAt.map { $0 + RecordingPolicy.quietLimit }
    }

    func held() -> Call {
        var call = self
        call.isHeld = true
        let isInCall = hadMarker && callLeftAt == nil
        if isInCall {
            call.quietSince = nil
        }
        return call
    }

    func continued(by activities: [AppActivity], now: Date) -> Call? {
        if isOver(at: now) { return nil }
        let activity = activities.first { $0.app == app }
        let usesMic = activity?.usesMic ?? false
        let playsSound = activity?.playsSound ?? false
        let isInCall = activity?.isInCall ?? false

        var call = self
        call.micReleasedAt = usesMic ? nil : (micReleasedAt ?? now)
        let isHeldInCall = isHeld && isInCall
        let isActive = usesMic || playsSound || isHeldInCall
        call.quietSince = isActive ? nil : (quietSince ?? now)
        call.hadMarker = hadMarker || isInCall
        let hasLeftCall = call.hadMarker && !isInCall && !usesMic
        call.callLeftAt = hasLeftCall ? (callLeftAt ?? now) : nil
        return call.isOver(at: now) ? nil : call
    }

    private func isOver(at now: Date) -> Bool {
        guard let endTime else { return false }
        return now >= endTime
    }
}
