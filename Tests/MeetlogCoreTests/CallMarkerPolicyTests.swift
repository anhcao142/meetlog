import Foundation
import MeetlogCore
import Testing

@Suite struct CallMarkerPolicyTests {
    let chrome: MeetingApp
    let teams: MeetingApp
    let zoom: MeetingApp
    var policy = RecordingPolicy()

    init() throws {
        chrome = try #require(MeetingApp.matching(bundleID: "com.google.Chrome"))
        teams = try #require(MeetingApp.matching(bundleID: "com.microsoft.teams2"))
        zoom = try #require(MeetingApp.matching(bundleID: "us.zoom.xos"))
    }

    private func time(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: seconds)
    }

    private func talking(_ app: MeetingApp, isInCall: Bool = true) -> AppActivity {
        AppActivity(app: app, usesMic: true, playsSound: true, isInCall: isInCall)
    }

    private func listening(_ app: MeetingApp) -> AppActivity {
        AppActivity(app: app, usesMic: false, playsSound: true, isInCall: true)
    }

    private func playing(_ app: MeetingApp) -> AppActivity {
        AppActivity(app: app, usesMic: false, playsSound: true, isInCall: false)
    }

    private func silent(_ app: MeetingApp, isInCall: Bool) -> AppActivity {
        AppActivity(app: app, usesMic: false, playsSound: false, isInCall: isInCall)
    }

    @Test mutating func startsWithMicOff() {
        #expect(policy.update([playing(teams)], now: time(0)) == nil)
        #expect(policy.nextCheck == time(5))
        #expect(policy.update([listening(teams)], now: time(5)) == .start(teams))
        #expect(policy.recordingApp == teams)
        #expect(policy.nextCheck == time(10))
    }

    @Test mutating func markerWithoutSoundDoesNotStart() {
        #expect(policy.update([silent(chrome, isInCall: true)], now: time(0)) == nil)
        #expect(policy.recordingApp == nil)
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func soundWithoutMarkerDoesNotStart() {
        #expect(policy.update([playing(chrome)], now: time(0)) == nil)
        #expect(policy.update([playing(chrome)], now: time(5)) == nil)
        #expect(policy.recordingApp == nil)
        #expect(policy.nextCheck == time(10))
    }

    @Test mutating func noCheckWhenIdle() {
        #expect(policy.update([], now: time(0)) == nil)
        #expect(policy.nextCheck == nil)
        _ = policy.update([playing(chrome)], now: time(1))
        _ = policy.update([silent(chrome, isInCall: false)], now: time(2))
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func appWithoutMarkerIsNotCheckedForSound() {
        _ = policy.update([playing(zoom)], now: time(0))
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func noListenOnlyLimitWhileInCall() {
        _ = policy.update([talking(teams)], now: time(0))
        #expect(policy.update([listening(teams)], now: time(100)) == nil)
        #expect(policy.update([listening(teams)], now: time(100 + 2 * RecordingPolicy.listenOnlyLimit)) == nil)
        #expect(policy.recordingApp == teams)
    }

    @Test mutating func endsAfterQuietLimitWhenMarkerGoesAndSoundGoesOn() {
        _ = policy.update([talking(chrome)], now: time(0))
        #expect(policy.update([playing(chrome)], now: time(100)) == nil)
        #expect(policy.nextCheck == time(105))
        #expect(policy.update([playing(chrome)], now: time(105)) == nil)
        #expect(policy.nextCheck == time(110))
        #expect(policy.update([playing(chrome)], now: time(110)) == .stop)
        #expect(policy.update([playing(chrome)], now: time(111)) == nil)
        #expect(policy.recordingApp == nil)
    }

    @Test mutating func micUseKeepsCallAfterMarkerGoes() {
        _ = policy.update([talking(chrome)], now: time(0))
        #expect(policy.update([talking(chrome, isInCall: false)], now: time(100)) == nil)
        #expect(policy.update([talking(chrome, isInCall: false)], now: time(200)) == nil)
        #expect(policy.update([playing(chrome)], now: time(300)) == nil)
        #expect(policy.update([playing(chrome)], now: time(310)) == .stop)
    }

    @Test mutating func shortMarkerGapDoesNotEndCall() {
        _ = policy.update([listening(chrome)], now: time(0))
        _ = policy.update([playing(chrome)], now: time(100))
        #expect(policy.update([listening(chrome)], now: time(109)) == nil)
        #expect(policy.update([playing(chrome)], now: time(115)) == nil)
        #expect(policy.update([listening(chrome)], now: time(120)) == nil)
        #expect(policy.recordingApp == chrome)
    }

    @Test mutating func silenceEndsCallWithMarker() {
        _ = policy.update([listening(teams)], now: time(0))
        #expect(policy.update([silent(teams, isInCall: true)], now: time(100)) == nil)
        #expect(policy.update([silent(teams, isInCall: true)], now: time(110)) == .stop)
    }

    @Test mutating func callWithoutMarkerKeepsListenOnlyLimit() {
        _ = policy.update([talking(chrome, isInCall: false)], now: time(0))
        _ = policy.update([playing(chrome)], now: time(100))
        #expect(policy.update([playing(chrome)], now: time(1899)) == nil)
        #expect(policy.update([playing(chrome)], now: time(1900)) == .stop)
    }

    @Test mutating func markerIsCheckedDuringMicUseUntilSeen() {
        _ = policy.update([talking(chrome, isInCall: false)], now: time(0))
        #expect(policy.nextCheck == time(5))
        _ = policy.update([talking(chrome)], now: time(5))
        #expect(policy.nextCheck == nil)
    }

    @Test mutating func heldCallWithMicOffDoesNotRestart() {
        _ = policy.update([listening(teams)], now: time(0))
        policy.stopByUser()
        #expect(policy.update([listening(teams)], now: time(5)) == nil)
        #expect(policy.nextCheck == time(10))
        #expect(policy.update([listening(teams)], now: time(2 * RecordingPolicy.listenOnlyLimit)) == nil)
        #expect(policy.recordingApp == nil)
    }

    @Test mutating func newCallStartsAfterHeldCallLosesMarker() {
        _ = policy.update([listening(teams)], now: time(0))
        policy.stopByUser()
        _ = policy.update([playing(teams)], now: time(100))
        #expect(policy.update([playing(teams)], now: time(110)) == nil)
        #expect(policy.update([listening(teams)], now: time(115)) == .start(teams))
    }

    @Test mutating func listenerDoesNotTakeOverFromMutedAppWithoutMarker() {
        _ = policy.update([talking(zoom, isInCall: false)], now: time(0))
        _ = policy.update([playing(zoom)], now: time(100))
        #expect(policy.update([listening(chrome), playing(zoom)], now: time(300)) == nil)
        #expect(policy.update([silent(chrome, isInCall: true), playing(zoom)], now: time(301)) == nil)
        #expect(policy.recordingApp == zoom)
    }

    @Test mutating func heldCallDoesNotRestartAfterSilence() {
        _ = policy.update([listening(teams)], now: time(0))
        policy.stopByUser()
        #expect(policy.update([silent(teams, isInCall: true)], now: time(60)) == nil)
        #expect(policy.update([silent(teams, isInCall: true)], now: time(90)) == nil)
        #expect(policy.update([listening(teams)], now: time(91)) == nil)
        #expect(policy.recordingApp == nil)
    }

    @Test mutating func callStoppedDuringSilenceDoesNotRestart() {
        _ = policy.update([listening(teams)], now: time(0))
        _ = policy.update([silent(teams, isInCall: true)], now: time(60))
        policy.stopByUser()
        #expect(policy.update([silent(teams, isInCall: true)], now: time(75)) == nil)
        #expect(policy.update([listening(teams)], now: time(76)) == nil)
        #expect(policy.recordingApp == nil)
    }

    @Test mutating func micUserTakesOverFromListener() {
        _ = policy.update([listening(teams)], now: time(0))
        #expect(policy.update([listening(teams), talking(chrome)], now: time(100)) == .stop)
        #expect(policy.update([listening(teams), talking(chrome)], now: time(100)) == .start(chrome))
        #expect(policy.update([listening(teams), talking(chrome)], now: time(200)) == nil)
    }

    @Test mutating func listenersDoNotTakeOverFromEachOther() {
        _ = policy.update([listening(teams)], now: time(0))
        #expect(policy.update([listening(chrome), listening(teams)], now: time(100)) == nil)
        #expect(policy.update([listening(chrome), playing(teams)], now: time(200)) == nil)
        #expect(policy.update([listening(chrome), listening(teams)], now: time(205)) == nil)
        #expect(policy.recordingApp == teams)
    }

    @Test mutating func micUserStartsBeforeListener() {
        #expect(policy.update([listening(chrome), talking(teams)], now: time(0)) == .start(teams))
    }
}
