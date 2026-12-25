import MeetlogCore
import Testing

@Suite struct ChromeTabTests {
    @Test(arguments: [
        ("Some video - YouTube - Audio playing", "Some video - YouTube"),
        ("Audio playing - Audio playing", "Audio playing"),
        ("Meeting notes - Audio playing", "Meeting notes"),
        ("Some video - YouTube - Audio muted", nil),
        ("Some video - YouTube - Audio playing - Memory usage - 19.5 MB", "Some video - YouTube"),
        ("Some video - YouTube - Audio playing - Pinned", "Some video - YouTube"),
        ("Some video - Audio playing now", nil),
        ("Meet - abc-defg-hij - Audio playing - Memory usage - 17.9 MB", nil),
        ("Some video - YouTube", nil),
        ("Meet - abc-defg-hij - Audio playing", nil),
        ("Meet - abc-defg-hij - Camera and microphone recording", nil),
        ("Meet: Weekly - Audio playing", nil),
        ("Meet - Audio playing", nil),
        (" - Audio playing", nil),
        ("", nil),
    ])
    func titleOfATabWithSound(label: String, title: String?) {
        #expect(ChromeTab.soundTitle(label: label) == title)
    }

    @Test(arguments: [
        (["Some video - YouTube - Audio playing", "Meeting notes"], true),
        (["Some video - YouTube", "Meet - abc-defg-hij - Microphone recording"], false),
        (["Meet - abc-defg-hij"], false),
        ([], false),
    ])
    func meetIsClosedWhenNoTabHasIt(labels: [String], isClosed: Bool) {
        #expect(ChromeTab.isMeetClosed(labels: labels) == isClosed)
    }
}
