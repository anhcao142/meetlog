import AVFoundation
import AppKit
import MeetlogCore
import MeetlogSearch
import MeetlogSpeech
import ServiceManagement
import UserNotifications
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let usualMeetingLength: TimeInterval = 30 * 60

    private let recordingsURL: URL
    private let transcriptsURL = URL.homeDirectory.appending(path: "Meetlog", directoryHint: .isDirectory)

    private lazy var statusMenu = StatusMenu(target: self)
    private lazy var notifier = Notifier { [unowned self] in statusMenu.open() }
    private lazy var recorder = MeetingRecorder(
        recordingsURL: recordingsURL,
        onStart: { [unowned self] in recordingStarted() },
        onStop: { [unowned self] recording in recordingStopped(recording) },
        onProblem: { [unowned self] problem in
            announcedProblems = []
            show(problem)
        })
    private lazy var writer = TranscriptWriter(
        transcriptsURL: transcriptsURL,
        onChange: { [unowned self] in
            refresh()
            searchWindow?.sync()
        },
        onProblem: { [unowned self] problem in show(problem) })
    private lazy var searchIndex = SearchIndex(
        file: recordingsURL.deletingLastPathComponent().appending(path: "search.sqlite", directoryHint: .notDirectory),
        transcriptsURL: transcriptsURL,
        timeZone: .autoupdatingCurrent)
    private var liveWindow: LiveWindow?
    private var searchWindow: SearchWindow?
    private var problem: Problem?
    private var announcedProblems: Set<Problem> = []
    private var recordingTimer: Timer?
    private var isRecordingChecked = false
    private var activity: (any NSObjectProtocol)?

    init(recordingsURL: URL) {
        self.recordingsURL = recordingsURL
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = shortcutMenu()
        UNUserNotificationCenter.current().delegate = notifier
        notifier.removeRecording()
        refresh()
        excludeRecordingsFromBackups()
        writeUnfinishedRecordings()
        recorder.start()
        Task {
            await AVCaptureDevice.requestAccess(for: .audio)
            refresh()
            await MeetingCalendar.requestAccess()
            await notifier.requestAccess()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        notifier.removeRecording()
        MeetingCaptures.finishBeforeQuit(recorder.recording?.captures)
        SpeakerReader.finishBeforeQuit(recorder.recording?.speakerReader)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        showStatus()
        statusMenu.showStartAtLogin(isOn: SMAppService.mainApp.status == .enabled)
    }

    @objc func stopRecording() {
        recorder.stopByUser()
    }

    @objc func showLiveTranscript() {
        guard let recording = recorder.recording else { return }
        if liveWindow?.recording !== recording {
            liveWindow?.close()
            liveWindow = LiveWindow(recording: recording) { [unowned self] in liveWindow = nil }
        }
        liveWindow?.show()
        recording.startTranscription()
    }

    @objc func searchTranscripts() {
        if searchWindow == nil {
            searchWindow = SearchWindow(index: searchIndex) { [unowned self] in searchWindow = nil }
        }
        searchWindow?.show()
    }

    @objc func openTranscriptsFolder() {
        do {
            try PrivateFile.createFolder(at: transcriptsURL)
        } catch {
            logger.error("Transcripts folder was not created: \(error, privacy: .public)")
            return
        }
        NSWorkspace.shared.open(transcriptsURL)
    }

    @objc func toggleStartAtLogin() {
        let loginItem = SMAppService.mainApp
        do {
            if loginItem.status == .enabled {
                try loginItem.unregister()
            } else {
                try loginItem.register()
            }
        } catch {
            let failure = error as NSError
            logger.error(
                "Start at login was not changed: \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
        }
        if loginItem.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    private func excludeRecordingsFromBackups() {
        var folder = recordingsURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try folder.setResourceValues(values)
        } catch {
            logger.error("Recordings were not excluded from backups: \(error, privacy: .public)")
        }
    }

    private func writeUnfinishedRecordings() {
        let folders: [RecordingFolder]
        do {
            folders = try RecordingFolder.unfinished(in: recordingsURL)
        } catch {
            logger.error("Recordings folder could not be read: \(error, privacy: .public)")
            return
        }
        for folder in folders {
            do {
                writer.write(try Recording(unfinished: folder))
            } catch {
                let name = folder.url.lastPathComponent
                logger.error("Recording \(name, privacy: .public) was left alone: \(error, privacy: .public)")
                show(.unreadableRecording)
            }
        }
    }

    private func recordingStarted() {
        problem = nil
        announcedProblems = []
        refresh()
        isRecordingChecked = false
        let timer = Timer(
            fireAt: Date() + 3, interval: 5, target: self, selector: #selector(checkRecording), userInfo: nil,
            repeats: true)
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        recordingTimer = timer
    }

    private func recordingStopped(_ recording: Recording) {
        recordingTimer?.invalidate()
        recordingTimer = nil
        notifier.removeRecording()
        writer.write(recording)
    }

    @objc private func checkRecording() {
        refresh()
        guard !isRecordingChecked, let recording = recorder.recording else { return }
        isRecordingChecked = true
        Task { await announce(recording) }
    }

    private func announce(_ recording: Recording) async {
        let info = recording.info
        let readings = await TranscriptWriter.readings(in: recording.folder)
        // With the current time as the end, a meeting that is about to finish would win over the one about to start.
        let event = await MeetingCalendar.event(
            for: info, end: info.start + Self.usualMeetingLength, meetCode: SpeakerReading.meetCode(in: readings))
        guard recorder.recording === recording, currentProblem == nil else { return }
        var callName = "a call in \(info.appName)"
        if let event, event.isMeeting(in: info.appName) {
            callName = event.title
        }
        notifier.announceRecording(callName: callName)
    }

    private func show(_ newProblem: Problem) {
        problem = newProblem
        refresh()
    }

    private func refresh() {
        showStatus()
        updateActivity()
        announceProblem()
    }

    private func showStatus() {
        statusMenu.show(status: statusText, isRecording: recorder.recording != nil)
    }

    private func announceProblem() {
        guard let currentProblem, currentProblem != .liveTranscriptStopped else { return }
        guard !announcedProblems.contains(currentProblem) else { return }
        announcedProblems.insert(currentProblem)
        if currentProblem == .othersSilentSoFar {
            announcedProblems.insert(.othersWereSilent)
        }
        notifier.announceProblem()
    }

    private var currentProblem: Problem? {
        let microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if microphoneStatus == .denied || microphoneStatus == .restricted { return .microphoneBlocked }
        if let captureProblem = recorder.recording?.captures?.problem { return captureProblem }
        if !writer.failedRecordings.isEmpty { return .transcriptFailed }
        return recorder.recording?.problem ?? problem
    }

    private var statusText: String {
        if let currentProblem { return currentProblem.rawValue }
        if let info = recorder.recording?.info {
            return "Recording \(info.appName) since \(info.start.formatted(date: .omitted, time: .shortened))"
        }
        return writer.isWriting ? "Writing the transcript…" : "Waiting for a meeting"
    }

    private func updateActivity() {
        let isBusy = recorder.recording != nil || writer.isWriting
        if isBusy, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiated, reason: "Recording or transcribing a meeting")
        }
        if !isBusy, let finished = activity {
            ProcessInfo.processInfo.endActivity(finished)
            activity = nil
        }
    }

    /// A menu bar app shows no main menu, but without one Command-C, Command-V, Command-A and Command-W do
    /// nothing in its windows.
    private func shortcutMenu() -> NSMenu {
        let shortcuts = NSMenu()
        shortcuts.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        shortcuts.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        shortcuts.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        shortcuts.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        shortcuts.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let shortcutsItem = NSMenuItem()
        shortcutsItem.submenu = shortcuts
        let mainMenu = NSMenu()
        mainMenu.addItem(shortcutsItem)
        return mainMenu
    }
}
