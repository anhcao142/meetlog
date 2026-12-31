import MeetlogCore
import Testing

@Suite struct ReadableAppTests {
    @Test func readsChromeTeamsAndSlackOnly() {
        let readableNames = MeetingApp.all.filter { ReadableApp($0) != nil }.map(\.name)
        #expect(readableNames == ["Microsoft Teams", "Slack", "Google Chrome"])
        #expect(MeetingApp.matching(bundleID: "com.google.Chrome").flatMap(ReadableApp.init) == .chrome)
        #expect(MeetingApp.matching(bundleID: "com.microsoft.teams2").flatMap(ReadableApp.init) == .teams)
        #expect(MeetingApp.matching(bundleID: "com.tinyspeck.slackmacgap").flatMap(ReadableApp.init) == .slack)
    }

    @Test(arguments: [
        ("Mute mic", false),
        ("Unmute mic", true),
        ("Mute mic (\u{21E7} \u{2318} M)", false),
        ("Unmute mic (\u{21E7} \u{2318} M)", true),
        ("Mute mic for everyone", nil),
        ("Unmute mic(", nil),
        ("Mute", nil),
        ("Unmute", nil),
        ("Test mic and speaker", nil),
        ("Mic is not available", nil),
        ("Selected microphone: Desk microphone, open", nil),
        ("Turn on microphone", nil),
        ("Turn off microphone", nil),
        ("", nil),
    ])
    func readsTheMicrophoneLabelOfTeams(label: String, isMuted: Bool?) {
        #expect(ReadableApp.teams.isMuted(microphoneLabel: label) == isMuted)
    }

    @Test(arguments: [
        ("Turn off microphone", false),
        ("Turn on microphone", true),
        ("Turn off microphone (\u{2318} + d)", false),
        ("Turn on microphone (ctrl + d)", true),
        ("Turn on microphone and camera", nil),
        ("Turn on microphone(", nil),
        ("Turn off camera", nil),
        ("Mute Anna's microphone", nil),
        ("Mute Turn on microphone's microphone", nil),
        ("Mute (m)", nil),
        ("Mute mic", nil),
        ("Unmute mic", nil),
        ("Unmute", nil),
        ("", nil),
    ])
    func readsTheMicrophoneLabelOfMeet(label: String, isMuted: Bool?) {
        #expect(ReadableApp.chrome.isMuted(microphoneLabel: label) == isMuted)
    }

    @Test(arguments: [
        ([true], true),
        ([true, true], true),
        ([false], false),
        ([true, false], false),
        ([false, nil], false),
        ([nil, true, false], false),
    ])
    func windowsThatAnswerDecide(windows: [Bool?], isMuted: Bool) {
        for wasMuted in [true, false, nil] {
            #expect(ReadableApp.isMuted(in: windows, before: wasMuted) == isMuted)
        }
    }

    @Test(arguments: [[], [nil], [true, nil], [nil, true]] as [[Bool?]])
    func anUnreadableWindowKeepsTheMute(windows: [Bool?]) {
        for wasMuted in [true, false, nil] {
            #expect(ReadableApp.isMuted(in: windows, before: wasMuted) == wasMuted)
        }
    }

    @Test(arguments: [true, false])
    func oldLabelOfAnUnseenWindowDoesNotDecide(isMuted: Bool) {
        for label in [isMuted, nil] {
            #expect(ReadableApp.mutes(ofUnseen: label, lastRead: isMuted, isCoveredMeet: false) == [])
            #expect(ReadableApp.mutes(ofUnseen: label, lastRead: isMuted, isCoveredMeet: true) == [nil])
        }
    }

    @Test(arguments: [true, false])
    func changedLabelOfAnUnseenWindowDecides(isMuted: Bool) {
        for isCoveredMeet in [true, false] {
            let mutes = ReadableApp.mutes(ofUnseen: isMuted, lastRead: !isMuted, isCoveredMeet: isCoveredMeet)
            #expect(mutes == [isMuted])
            #expect(ReadableApp.isMuted(in: mutes, before: !isMuted) == isMuted)
        }
    }

    @Test func coveredMeetWindowWithoutAButtonIsUnknown() {
        #expect(ReadableApp.mutes(ofUnseen: nil, lastRead: nil, isCoveredMeet: true) == [nil])
    }

    @Test func oldMuteOfAHiddenTabDoesNotUndoAnUnmuteElsewhere() {
        let hiddenTab = ReadableApp.mutes(ofUnseen: true, lastRead: true, isCoveredMeet: false)
        #expect(ReadableApp.isMuted(in: [false] + hiddenTab, before: true) == false)
        #expect(ReadableApp.isMuted(in: hiddenTab, before: false) == false)
    }

    @Test func coveredCallStaysUnmutedBehindAMutedPageBeforeJoining() {
        let coveredCall = ReadableApp.mutes(ofUnseen: false, lastRead: false, isCoveredMeet: true)
        #expect(ReadableApp.isMuted(in: [true] + coveredCall, before: false) == false)
    }

    @Test func smallTeamsWindowMutesWhileTheCoveredOneSaysUnmuted() {
        let coveredCall = ReadableApp.mutes(ofUnseen: false, lastRead: false, isCoveredMeet: false)
        #expect(ReadableApp.isMuted(in: [true] + coveredCall, before: false) == true)
    }

    @Test func looksForAMissingButtonOnEveryTurnOnlyInChromeWhileMuted() {
        #expect(ReadableApp.chrome.isWalkDue(hasButton: false, isMuted: true))
        #expect(!ReadableApp.chrome.isWalkDue(hasButton: true, isMuted: true))
        #expect(!ReadableApp.chrome.isWalkDue(hasButton: false, isMuted: false))
        #expect(!ReadableApp.chrome.isWalkDue(hasButton: false, isMuted: nil))
        #expect(!ReadableApp.teams.isWalkDue(hasButton: false, isMuted: true))
    }
}
