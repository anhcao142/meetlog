import MeetlogCore
import Testing

@Suite struct ReadableAppTests {
    @Test func readsChromeAndTeamsOnly() {
        let readableNames = MeetingApp.all.filter { ReadableApp($0) != nil }.map(\.name)
        #expect(readableNames == ["Microsoft Teams", "Google Chrome"])
        #expect(MeetingApp.matching(bundleID: "com.google.Chrome").flatMap(ReadableApp.init) == .chrome)
        #expect(MeetingApp.matching(bundleID: "com.microsoft.teams2").flatMap(ReadableApp.init) == .teams)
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

    @Test func looksForAMissingButtonOnEveryTurnOnlyWhileMuted() {
        for app in ReadableApp.allCases {
            #expect(app.isWalkDue(hasButton: false, isMuted: true, isButtonElsewhere: false))
            #expect(!app.isWalkDue(hasButton: true, isMuted: true, isButtonElsewhere: false))
            #expect(!app.isWalkDue(hasButton: false, isMuted: false, isButtonElsewhere: false))
            #expect(!app.isWalkDue(hasButton: false, isMuted: nil, isButtonElsewhere: false))
        }
    }

    @Test func otherTeamsWindowsWaitWhileOneHasTheButton() {
        #expect(!ReadableApp.teams.isWalkDue(hasButton: false, isMuted: true, isButtonElsewhere: true))
        #expect(ReadableApp.chrome.isWalkDue(hasButton: false, isMuted: true, isButtonElsewhere: true))
    }
}
