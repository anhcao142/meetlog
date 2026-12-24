import Foundation

public struct MeetingApp: Sendable, Hashable {
    public let name: String
    public let bundleIDPrefixes: [String]

    public static let all: [MeetingApp] = [
        MeetingApp(name: "Microsoft Teams", bundleIDPrefixes: ["com.microsoft.teams2", "com.microsoft.vcxpc"]),
        MeetingApp(name: "Zoom", bundleIDPrefixes: ["us.zoom"]),
        MeetingApp(name: "Slack", bundleIDPrefixes: ["com.tinyspeck.slackmacgap"]),
        MeetingApp(name: "Google Chrome", bundleIDPrefixes: ["com.google.Chrome"]),
        MeetingApp(name: "Arc", bundleIDPrefixes: ["company.thebrowser.Browser"]),
        MeetingApp(
            name: "Firefox",
            bundleIDPrefixes: [
                "org.mozilla.firefox",
                "org.mozilla.plugincontainer",
                "org.mozilla.firefox-media-plugin-helper",
            ]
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
