import CoreAudio
import MeetlogCore

struct AudioProcess {
    let objectID: AudioObjectID
    let app: MeetingApp

    var usesMic: Bool { isRunning(kAudioProcessPropertyIsRunningInput) }
    var playsSound: Bool { isRunning(kAudioProcessPropertyIsRunningOutput) }

    var inputDevices: [InputDevice] {
        let objectIDs = try? objectID.objectIDs(
            of: kAudioProcessPropertyDevices,
            scope: kAudioObjectPropertyScopeInput
        )
        return (objectIDs ?? []).map(InputDevice.init(objectID:))
    }

    static func meetingAppProcesses() throws -> [AudioProcess] {
        try AudioObjectID.system.objectIDs(of: kAudioHardwarePropertyProcessObjectList).compactMap { objectID in
            // The read fails when the process quit after the list was made.
            guard let bundleID = try? objectID.string(of: kAudioProcessPropertyBundleID) else { return nil }
            return MeetingApp.matching(bundleID: bundleID).map { AudioProcess(objectID: objectID, app: $0) }
        }
    }

    private func isRunning(_ selector: AudioObjectPropertySelector) -> Bool {
        (try? objectID.flag(selector)) ?? false
    }
}
