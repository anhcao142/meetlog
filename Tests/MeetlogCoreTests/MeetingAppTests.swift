import MeetlogCore
import Testing

@Suite struct MeetingAppTests {
    @Test(arguments: [
        ("com.microsoft.teams2", "Microsoft Teams"),
        ("com.microsoft.teams2.modulehost", "Microsoft Teams"),
        ("com.microsoft.teams2.helper", "Microsoft Teams"),
        ("com.microsoft.vcxpc", "Microsoft Teams"),
        ("us.zoom.xos", "Zoom"),
        ("us.zoom.ZoomHybridConf", "Zoom"),
        ("us.zoom.caphost", "Zoom"),
        ("com.tinyspeck.slackmacgap", "Slack"),
        ("com.tinyspeck.slackmacgap.helper", "Slack"),
        ("com.google.Chrome", "Google Chrome"),
        ("com.google.Chrome.helper.renderer", "Google Chrome"),
        ("company.thebrowser.Browser", "Arc"),
        ("company.thebrowser.browser.helper", "Arc"),
        ("org.mozilla.firefox", "Firefox"),
        ("org.mozilla.plugincontainer", "Firefox"),
        ("org.mozilla.firefox-media-plugin-helper", "Firefox"),
    ])
    func matchesAppAndItsHelpers(bundleID: String, name: String) {
        #expect(MeetingApp.matching(bundleID: bundleID)?.name == name)
    }

    @Test func ignoresLetterCase() {
        #expect(MeetingApp.matching(bundleID: "COM.GOOGLE.chrome.Helper")?.name == "Google Chrome")
    }

    @Test(arguments: [
        "",
        "com.microsoft.teams",
        "com.microsoft.teams20",
        "com.google.ChromeRemoteDesktop",
        "com.google.GoogleUpdater",
        "org.mozilla.thunderbird",
        "org.example.com.google.Chrome",
    ])
    func rejectsOtherApps(bundleID: String) {
        #expect(MeetingApp.matching(bundleID: bundleID) == nil)
    }

    @Test func listsEveryApp() {
        let names = MeetingApp.all.map(\.name)
        #expect(names == ["Microsoft Teams", "Zoom", "Slack", "Google Chrome", "Arc", "Firefox"])
    }
}
