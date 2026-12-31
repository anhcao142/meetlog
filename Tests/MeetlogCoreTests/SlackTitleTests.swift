import MeetlogCore
import Testing

@Suite struct SlackTitleTests {
    @Test(arguments: [
        ("Jane Doe (DM) - Example Team - Slack", "Example Team"),
        ("Jane Doe (DM) - Example Team - 1 new item - Slack", "Example Team"),
        ("Jane Doe (DM) - Example Team - 3 new items - Slack", "Example Team"),
        ("plans - 2026 (Channel) - Example Team - Slack", "Example Team"),
        ("plans - 2026 (Channel) - Example Team - 12 new items - Slack", "Example Team"),
        ("Jane Doe (DM) - Example Team - Slack 🔊", "Example Team"),
        ("Jane Doe (DM) - Example Team - 3 new items - Slack 🔊", "Example Team"),
        ("Jane Doe - Example Team - 1 new item - Slack", "Example Team"),
        ("Jane Doe (DM) - Example Team - Slack [Main] 🏠", nil),
        ("* Jane Doe (DM) - Example Team - 5 new items - Slack [Main] 🏠🔊", nil),
        ("- Example Team - Slack", nil),
        ("- Example Team - 1 new item - Slack", nil),
        ("Example Team - Slack", nil),
        ("Example Team - Slack 🔊", nil),
        ("Jane Doe (DM) - Example Team - Slack Help", nil),
        ("Example Team - 3 new items - Slack", nil),
        ("Slack", nil),
        ("", nil),
        (" - Example Team - Slack", nil),
        ("Jane Doe (DM) - Example Team", nil),
        ("Slack - Example Team - Google Chrome", nil),
    ])
    func workspaceOfATitle(title: String, workspace: String?) {
        #expect(SlackTitle.workspace(in: title) == workspace)
    }
}
