import AppKit
import MeetlogAudio
import MeetlogCore
import MeetlogSpeech
import os

@MainActor
final class MeetingRecorder: NSObject {
    private(set) var recording: Recording?
    private var policy = RecordingPolicy()
    private var checkTimer: Timer?
    private var isAsleep = false
    private lazy var watcher = MeetingAppWatcher { [weak self] activities in
        self?.update(activities)
    }

    private let recordingsURL: URL
    private let onStart: () -> Void
    private let onStop: (Recording) -> Void
    private let onProblem: (Problem) -> Void

    init(
        recordingsURL: URL,
        onStart: @escaping () -> Void,
        onStop: @escaping (Recording) -> Void,
        onProblem: @escaping (Problem) -> Void
    ) {
        self.recordingsURL = recordingsURL
        self.onStart = onStart
        self.onStop = onStop
        self.onProblem = onProblem
    }

    func start() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.addObserver(
            self, selector: #selector(systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspaceCenter.addObserver(
            self, selector: #selector(systemDidWake), name: NSWorkspace.didWakeNotification, object: nil)
        watcher.start()
    }

    func stopByUser() {
        policy.stopByUser()
        stopRecording()
        scheduleCheck()
    }

    @objc private func systemWillSleep() {
        isAsleep = true
        policy.stopForSleep()
        stopRecording()
        scheduleCheck()
    }

    @objc private func systemDidWake() {
        isAsleep = false
        update(watcher.activities())
    }

    @objc private func check() {
        update(watcher.activities())
    }

    private func update(_ activities: [AppActivity]) {
        // Meeting apps can still change their sound between the sleep notice and the sleep itself.
        guard !isAsleep else { return }
        switch policy.update(activities, now: Date()) {
        case .start(let app): startRecording(app)
        case .stop: stopRecording()
        case nil: break
        }
        scheduleCheck()
    }

    private func scheduleCheck() {
        checkTimer?.invalidate()
        checkTimer = nil
        guard let nextCheck = policy.nextCheck else { return }
        let timer = Timer(
            fireAt: nextCheck, interval: 0, target: self, selector: #selector(check), userInfo: nil, repeats: false)
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        checkTimer = timer
    }

    private func startRecording(_ app: MeetingApp) {
        let startHostTime = mach_absolute_time()
        let info = RecordingInfo(appName: app.name, start: Date())
        let folder: RecordingFolder
        do {
            folder = try RecordingFolder.create(in: recordingsURL, info: info)
        } catch {
            logger.error("Recording folder was not created: \(error, privacy: .public)")
            onProblem(.recordingFailed)
            return
        }
        let captures = MeetingCaptures(
            microphone: StreamCapture(source: .microphone(of: app), file: folder.meFile, startHostTime: startHostTime),
            others: StreamCapture(source: .app(app), file: folder.othersFile, startHostTime: startHostTime))
        let isChrome = app == MeetingApp.matching(bundleID: MeetWindows.chromeID)
        let speakerReader =
            isChrome
            ? SpeakerReader(recordingStart: info.start, folder: folder, setMuted: captures.microphone.setMuted) : nil
        recording = Recording(info: info, folder: folder, captures: captures, speakerReader: speakerReader)
        onStart()
        captures.start()
        speakerReader?.start()
    }

    private func stopRecording() {
        guard let stopped = recording else { return }
        recording = nil
        stopped.speakerReader?.stop()
        onStop(stopped)
    }
}
