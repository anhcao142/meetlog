import AppKit
import ApplicationServices
import MeetlogCore

enum SlackWindows {
    static func workspace() throws -> String? {
        var workspaces: Set<String> = []
        for process in NSRunningApplication.runningApplications(withBundleIdentifier: ReadableApp.slack.bundleID) {
            let app = AXUIElementCreateApplication(process.processIdentifier)
            let windows = try app.values(of: [kAXWindowsAttribute])[kAXWindowsAttribute] as? [AXUIElement] ?? []
            for window in windows {
                let values = try window.valuesIfPresent(of: [kAXTitleAttribute])
                let title = values?[kAXTitleAttribute] as? String
                if let workspace = title.flatMap(SlackTitle.workspace) {
                    workspaces.insert(workspace)
                }
            }
        }
        return workspaces.count == 1 ? workspaces.first : nil
    }
}
