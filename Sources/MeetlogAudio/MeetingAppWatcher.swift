import CoreAudio
import Foundation
import MeetlogCore

@MainActor
public final class MeetingAppWatcher {
    private let onChange: @MainActor ([AppActivity]) -> Void
    private var systemListeners: [PropertyListener] = []
    private var processListeners: [AudioObjectID: [PropertyListener]] = [:]
    private var lastActivities: [AppActivity] = []
    private var appsInCall: Set<MeetingApp> = []

    public init(onChange: @escaping @MainActor ([AppActivity]) -> Void) {
        self.onChange = onChange
    }

    public func start() {
        guard systemListeners.isEmpty else { return }
        listenToSystem()
        lastActivities = readActivities()
        onChange(lastActivities)
    }

    public func activities() -> [AppActivity] {
        lastActivities = readActivities()
        return lastActivities
    }

    private func listenToSystem() {
        systemListeners = [
            PropertyListener(.system, kAudioHardwarePropertyProcessObjectList, queue: .main) { [weak self] in
                MainActor.assumeIsolated { self?.refresh() }
            },
            PropertyListener(.system, kAudioHardwarePropertyServiceRestarted, queue: .main) { [weak self] in
                MainActor.assumeIsolated { self?.reconnect() }
            },
        ]
    }

    private func reconnect() {
        processListeners = [:]
        listenToSystem()
        refresh()
    }

    private func refresh() {
        let activities = readActivities()
        guard activities != lastActivities else { return }
        lastActivities = activities
        onChange(activities)
    }

    private func readActivities() -> [AppActivity] {
        let processes: [AudioProcess]
        do {
            processes = try AudioProcess.meetingAppProcesses()
        } catch {
            audioLog.error("Could not list the audio processes: \(error.localizedDescription)")
            return lastActivities
        }
        if !systemListeners.isEmpty {
            listen(to: processes)
        }
        if !processes.isEmpty {
            readAppsInCall()
        }
        return Dictionary(grouping: processes, by: \.app)
            .map { app, processes in
                AppActivity(
                    app: app,
                    usesMic: processes.contains(where: \.usesMic),
                    playsSound: processes.contains(where: \.playsSound),
                    isInCall: appsInCall.contains(app)
                )
            }
            .sorted { $0.app.name < $1.app.name }
    }

    private func readAppsInCall() {
        do {
            appsInCall = try CallMarker.appsInCall()
        } catch {
            audioLog.error("Could not read which apps are in a call: \(error.localizedDescription)")
        }
    }

    private func listen(to processes: [AudioProcess]) {
        let objectIDs = Set(processes.map(\.objectID))
        processListeners = processListeners.filter { objectIDs.contains($0.key) }
        for objectID in objectIDs where processListeners[objectID] == nil {
            // macOS sends no change events for IsRunningInput and IsRunningOutput, although their values change.
            let changes = [
                (kAudioProcessPropertyIsRunning, kAudioObjectPropertyScopeGlobal),
                (kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput),
                (kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput),
            ]
            processListeners[objectID] = changes.map { selector, scope in
                PropertyListener(objectID, selector, scope: scope, queue: .main) { [weak self] in
                    MainActor.assumeIsolated { self?.refresh() }
                }
            }
        }
    }
}
