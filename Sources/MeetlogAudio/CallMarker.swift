import AppKit
import IOKit.pwr_mgt
import MeetlogCore

enum CallMarker {
    static let assertionNames = ["WebRTC has active PeerConnections", "Microsoft Teams Call in progress"]

    static func appsInCall() throws -> Set<MeetingApp> {
        let apps = try holderPIDs().compactMap { pid in
            NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.flatMap(MeetingApp.matching(bundleID:))
        }
        return Set(apps)
    }

    static func holderPIDs() throws -> [pid_t] {
        var result: Unmanaged<CFDictionary>?
        try check(IOPMCopyAssertionsByProcess(&result), "read the power assertions")
        let assertionsByPID = result?.takeRetainedValue() as? [pid_t: [[String: Any]]] ?? [:]
        return assertionsByPID.filter { $0.value.contains(where: isMarker) }.map(\.key)
    }

    private static func isMarker(_ assertion: [String: Any]) -> Bool {
        guard let name = assertion[kIOPMAssertionNameKey] as? String else { return false }
        return assertionNames.contains(name)
    }
}
