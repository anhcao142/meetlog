public struct MeetingApp: Sendable, Hashable {
    public let name: String
    public let bundleIDPrefixes: [String]
    public let hasCallMarker: Bool

    public static let all: [MeetingApp] = [
        MeetingApp(
            name: "Microsoft Teams",
            bundleIDPrefixes: ["com.microsoft.teams2", "com.microsoft.vcxpc"],
            hasCallMarker: true
        ),
        MeetingApp(name: "Zoom", bundleIDPrefixes: ["us.zoom"], hasCallMarker: false),
        MeetingApp(name: "Slack", bundleIDPrefixes: ["com.tinyspeck.slackmacgap"], hasCallMarker: true),
        MeetingApp(name: "Google Chrome", bundleIDPrefixes: ["com.google.Chrome"], hasCallMarker: true),
        MeetingApp(name: "Arc", bundleIDPrefixes: ["company.thebrowser.Browser"], hasCallMarker: true),
        MeetingApp(
            name: "Firefox",
            bundleIDPrefixes: [
                "org.mozilla.firefox",
                "org.mozilla.plugincontainer",
                "org.mozilla.firefox-media-plugin-helper",
            ],
            hasCallMarker: false
        ),
    ]

    public static func matching(bundleID: String) -> MeetingApp? {
        all.first { $0.owns(bundleID: bundleID) }
    }

    private func owns(bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        return bundleIDPrefixes.map { $0.lowercased() }.contains { id == $0 || id.hasPrefix($0 + ".") }
    }
}
