import AppKit
import ApplicationServices
import MeetlogCore

enum SlackWindows {
    static func titles() throws -> [String] {
        var titles: [String] = []
        for process in NSRunningApplication.runningApplications(withBundleIdentifier: ReadableApp.slack.bundleID) {
            let app = AXUIElementCreateApplication(process.processIdentifier)
            let windows = try app.values(of: [kAXWindowsAttribute])[kAXWindowsAttribute] as? [AXUIElement] ?? []
            for window in windows {
                let values = try window.valuesIfPresent(of: [kAXTitleAttribute])
                if let title = values?[kAXTitleAttribute] as? String {
                    titles.append(title)
                }
            }
        }
        return titles
    }
}
