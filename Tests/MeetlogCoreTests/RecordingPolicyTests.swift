import Foundation
import MeetlogCore
import Testing

@Suite struct RecordingPolicyTests {
    let firefox: MeetingApp
    let zoom: MeetingApp
    var policy = RecordingPolicy()

    init() throws {
        firefox = try #require(MeetingApp.matching(bundleID: "org.mozilla.firefox"))
        zoom = try #require(MeetingApp.matching(bundleID: "us.zoom.xos"))
    }

    private func time(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: seconds)
    }

    private func talking(_ app: MeetingApp) -> AppActivity {
        AppActivity(app: app, usesMic: true, playsSound: true, isInCall: false)
    }

    private func muted(_ app: MeetingApp) -> AppActivity {
        AppActivity(app: app, usesMic: false, playsSound: true, isInCall: false)
    }

    private func silent(_ app: MeetingApp) -> AppActivity {
        AppActivity(app: app, usesMic: false, playsSound: false, isInCall: false)
    }

    @Test mutating func staysIdleWithoutMic() {
        #expect(policy.update([], now: time(0)) == nil)
        #expect(policy.update([muted(firefox)], now: time(1)) == nil)
        #expect(policy.recordingApp == nil)
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func startsFirstAppThatUsesMic() {
        let action = policy.update([muted(firefox), talking(zoom)], now: time(0))
        #expect(action == .start(zoom))
        #expect(policy.recordingApp == zoom)
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func startsOnMicWithoutSound() {
        let activity = AppActivity(app: firefox, usesMic: true, playsSound: false, isInCall: false)
        #expect(policy.update([activity], now: time(0)) == .start(firefox))
        #expect(policy.update([activity], now: time(5000)) == nil)
        #expect(policy.recordingApp == firefox)
    }

    @Test mutating func keepsRecordingThroughFiveMinuteMute() {
        _ = policy.update([talking(firefox)], now: time(0))
        #expect(policy.update([muted(firefox)], now: time(600)) == nil)
        #expect(policy.nextCheck == time(600 + RecordingPolicy.listenOnlyLimit))
        #expect(policy.update([muted(firefox)], now: time(900)) == nil)
        #expect(policy.update([talking(firefox)], now: time(900)) == nil)
        #expect(policy.recordingApp == firefox)
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func stopsAtListenOnlyLimit() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([muted(firefox)], now: time(100))
        #expect(policy.update([muted(firefox)], now: time(1899)) == nil)
        #expect(policy.update([muted(firefox)], now: time(1900)) == .stop)
        #expect(policy.recordingApp == nil)
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func micUseRestartsListenOnlyLimit() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([muted(firefox)], now: time(100))
        _ = policy.update([talking(firefox)], now: time(1000))
        _ = policy.update([muted(firefox)], now: time(1100))
        #expect(policy.update([muted(firefox)], now: time(1900)) == nil)
        #expect(policy.nextCheck == time(1100 + RecordingPolicy.listenOnlyLimit))
    }

    @Test mutating func shortSilenceDoesNotRestartListenOnlyLimit() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([muted(firefox)], now: time(100))
        _ = policy.update([silent(firefox)], now: time(500))
        #expect(policy.update([muted(firefox)], now: time(505)) == nil)
        #expect(policy.nextCheck == time(100 + RecordingPolicy.listenOnlyLimit))
    }

    @Test mutating func stopsAfterQuietLimit() {
        _ = policy.update([talking(firefox)], now: time(0))
        #expect(policy.update([silent(firefox)], now: time(3600)) == nil)
        #expect(policy.nextCheck == time(3610))
        #expect(policy.update([silent(firefox)], now: time(3609)) == nil)
        #expect(policy.nextCheck == time(3610))
        #expect(policy.update([silent(firefox)], now: time(3610)) == .stop)
        #expect(policy.recordingApp == nil)
    }

    @Test mutating func missingAppCountsAsQuiet() {
        _ = policy.update([talking(firefox)], now: time(0))
        #expect(policy.update([], now: time(50)) == nil)
        #expect(policy.recordingApp == firefox)
        #expect(policy.update([], now: time(60)) == .stop)
    }

    @Test mutating func returnWithinQuietLimitCancelsCountdown() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([], now: time(50))
        #expect(policy.update([talking(firefox)], now: time(59)) == nil)
        #expect(policy.nextCheck == nil)
        #expect(policy.update([], now: time(65)) == nil)
        #expect(policy.update([], now: time(74)) == nil)
        #expect(policy.update([], now: time(75)) == .stop)
    }

    @Test mutating func startsAgainAfterStop() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([], now: time(50))
        _ = policy.update([], now: time(60))
        #expect(policy.update([talking(firefox)], now: time(61)) == .start(firefox))
    }

    @Test mutating func returnAfterQuietLimitIsNewCall() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([], now: time(50))
        #expect(policy.update([talking(firefox)], now: time(500)) == .stop)
        #expect(policy.nextCheck == time(500))
        #expect(policy.update([talking(firefox)], now: time(500)) == .start(firefox))
    }

    @Test mutating func stopByUserHoldsAppThroughMuteAndUnmute() {
        _ = policy.update([talking(firefox)], now: time(0))
        policy.stopByUser()
        #expect(policy.recordingApp == nil)
        #expect(policy.nextCheck == nil)
        #expect(policy.update([talking(firefox)], now: time(10)) == nil)
        #expect(policy.update([muted(firefox)], now: time(100)) == nil)
        #expect(policy.nextCheck == time(100 + RecordingPolicy.listenOnlyLimit))
        #expect(policy.update([talking(firefox)], now: time(400)) == nil)
        #expect(policy.nextCheck == nil)
        #expect(policy.update([silent(firefox)], now: time(500)) == nil)
        #expect(policy.nextCheck == time(510))
        #expect(policy.update([talking(firefox)], now: time(509)) == nil)
        #expect(policy.recordingApp == nil)
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func newCallStartsAfterHeldCallEnds() {
        _ = policy.update([talking(firefox)], now: time(0))
        policy.stopByUser()
        #expect(policy.update([], now: time(100)) == nil)
        #expect(policy.nextCheck == time(110))
        #expect(policy.update([], now: time(110)) == nil)
        #expect(policy.nextCheck == nil)
        #expect(policy.update([talking(firefox)], now: time(111)) == .start(firefox))
    }

    @Test mutating func newCallStartsWhenHoldCheckWasMissed() {
        _ = policy.update([talking(firefox)], now: time(0))
        policy.stopByUser()
        _ = policy.update([], now: time(100))
        #expect(policy.update([talking(firefox)], now: time(5000)) == .start(firefox))
    }

    @Test mutating func stopByUserWhileMutedKeepsCountdown() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([muted(firefox)], now: time(100))
        policy.stopByUser()
        #expect(policy.nextCheck == time(1900))
        #expect(policy.update([muted(firefox)], now: time(200)) == nil)
        #expect(policy.update([talking(firefox)], now: time(300)) == nil)
        #expect(policy.update([muted(firefox)], now: time(400)) == nil)
        #expect(policy.nextCheck == time(2200))
        #expect(policy.update([muted(firefox)], now: time(2200)) == nil)
        #expect(policy.nextCheck == nil)
        #expect(policy.update([talking(firefox)], now: time(2201)) == .start(firefox))
    }

    @Test mutating func nextCheckIsEarliestOfRecordingAndHold() {
        _ = policy.update([talking(firefox)], now: time(0))
        policy.stopByUser()
        #expect(policy.update([muted(firefox), talking(zoom)], now: time(100)) == .start(zoom))
        #expect(policy.nextCheck == time(1900))
        _ = policy.update([muted(firefox)], now: time(200))
        #expect(policy.nextCheck == time(210))
        #expect(policy.update([muted(firefox)], now: time(210)) == .stop)
        #expect(policy.nextCheck == time(1900))
    }

    @Test mutating func stopByUserHoldsBackOnlyThatApp() {
        _ = policy.update([talking(firefox)], now: time(0))
        policy.stopByUser()
        #expect(policy.update([talking(firefox), talking(zoom)], now: time(10)) == .start(zoom))
        policy.stopByUser()
        #expect(policy.update([talking(firefox), talking(zoom)], now: time(20)) == nil)
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func stopByUserWhileIdleHoldsNothingBack() {
        policy.stopByUser()
        #expect(policy.update([talking(firefox)], now: time(0)) == .start(firefox))
    }

    @Test mutating func secondAppTakesOverAfterStop() {
        _ = policy.update([talking(firefox)], now: time(0))
        #expect(policy.update([talking(zoom), talking(firefox)], now: time(10)) == nil)
        #expect(policy.recordingApp == firefox)
        #expect(policy.update([talking(zoom)], now: time(20)) == nil)
        #expect(policy.nextCheck == time(30))
        #expect(policy.update([talking(zoom)], now: time(30)) == .stop)
        #expect(policy.nextCheck == time(30))
        #expect(policy.update([talking(zoom)], now: time(30)) == .start(zoom))
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func secondAppTakesOverAfterStopByUser() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([talking(firefox), talking(zoom)], now: time(10))
        policy.stopByUser()
        #expect(policy.nextCheck == time(10))
        #expect(policy.update([talking(firefox), talking(zoom)], now: time(11)) == .start(zoom))
    }

    @Test mutating func secondAppThatLeftDoesNotStart() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([talking(firefox), talking(zoom)], now: time(10))
        _ = policy.update([], now: time(20))
        #expect(policy.update([], now: time(30)) == .stop)
        #expect(policy.nextCheck == nil)
        #expect(policy.update([], now: time(31)) == nil)
    }

    @Test mutating func secondAppTakesOverWhenFirstOnlyPlaysSound() {
        _ = policy.update([talking(firefox)], now: time(0))
        _ = policy.update([muted(firefox)], now: time(100))
        #expect(policy.update([muted(firefox), talking(zoom)], now: time(300)) == .stop)
        #expect(policy.recordingApp == nil)
        #expect(policy.nextCheck == time(300))
        #expect(policy.update([muted(firefox), talking(zoom)], now: time(300)) == .start(zoom))
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func takeoverWaitsForQuietLimitSinceMicRelease() {
        _ = policy.update([talking(firefox), talking(zoom)], now: time(0))
        #expect(policy.update([muted(firefox), talking(zoom)], now: time(100)) == nil)
        #expect(policy.nextCheck == time(110))
        #expect(policy.update([muted(firefox), talking(zoom)], now: time(109)) == nil)
        #expect(policy.recordingApp == firefox)
        #expect(policy.update([muted(firefox), talking(zoom)], now: time(110)) == .stop)
        #expect(policy.update([muted(firefox), talking(zoom)], now: time(110)) == .start(zoom))
    }

    @Test mutating func micUseBeforeQuietLimitPreventsTakeover() {
        _ = policy.update([talking(firefox), talking(zoom)], now: time(0))
        _ = policy.update([muted(firefox), talking(zoom)], now: time(100))
        #expect(policy.update([talking(firefox), talking(zoom)], now: time(109)) == nil)
        #expect(policy.nextCheck == nil)
        #expect(policy.update([talking(firefox), talking(zoom)], now: time(5000)) == nil)
        #expect(policy.recordingApp == firefox)
    }

    @Test mutating func takeoverCheckEndsWhenSecondAppLeaves() {
        _ = policy.update([talking(firefox), talking(zoom)], now: time(0))
        _ = policy.update([muted(firefox), talking(zoom)], now: time(100))
        #expect(policy.update([muted(firefox)], now: time(105)) == nil)
        #expect(policy.nextCheck == time(1900))
        #expect(policy.update([muted(firefox)], now: time(200)) == nil)
        #expect(policy.recordingApp == firefox)
    }

    @Test mutating func heldAppDoesNotTakeOver() {
        _ = policy.update([talking(firefox)], now: time(0))
        policy.stopByUser()
        _ = policy.update([talking(firefox), talking(zoom)], now: time(10))
        #expect(policy.update([talking(firefox), muted(zoom)], now: time(100)) == nil)
        #expect(policy.nextCheck == time(1900))
        #expect(policy.update([talking(firefox), muted(zoom)], now: time(200)) == nil)
        #expect(policy.recordingApp == zoom)
    }

    @Test mutating func stopForSleepForgetsRecordingAndWaitingApp() {
        _ = policy.update([talking(firefox), talking(zoom)], now: time(0))
        _ = policy.update([muted(firefox), talking(zoom)], now: time(100))
        policy.stopForSleep()
        #expect(policy.recordingApp == nil)
        #expect(policy.nextCheck == nil)
        #expect(policy.update([talking(firefox)], now: time(5000)) == .start(firefox))
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func stopForSleepKeepsHolds() {
        _ = policy.update([talking(firefox)], now: time(0))
        policy.stopByUser()
        _ = policy.update([talking(firefox), talking(zoom)], now: time(10))
        policy.stopForSleep()
        #expect(policy.update([talking(firefox)], now: time(5000)) == nil)
        #expect(policy.update([talking(firefox), talking(zoom)], now: time(5001)) == .start(zoom))
    }
}
