import ApplicationServices
import Foundation
import MeetlogCore
import MeetlogSpeech
import Synchronization
import os

final class CallReader: @unchecked Sendable {
    private static let searchInterval: TimeInterval = 2
    private static let readInterval: TimeInterval = 0.5
    private static let timerLeeway = DispatchTimeInterval.milliseconds(100)
    private static let messagingTimeout: Float = 0.5
    private static let quitLimit: TimeInterval = 1

    // Shared, so that a new recording looks at the app only after the last one put its setting back.
    private static let queue = DispatchQueue(
        label: "io.github.anhcao142.meetlog.speakers", qos: .utility, autoreleaseFrequency: .workItem)

    private let app: ReadableApp
    private let recordingStart: Date
    private let file: Mutex<SpeakerFile?>
    private let setMuted: @Sendable (Bool) -> Void
    private lazy var windows = CallWindows(of: app) { [unowned self] in isStopped }
    private var slackCall = SlackCall()
    private var ownNames: Set<String> = [NSFullUserName()]
    private var timer: (any DispatchSourceTimer)?

    init(
        app: ReadableApp,
        recordingStart: Date,
        folder: RecordingFolder,
        setMuted: @escaping @Sendable (Bool) -> Void
    ) {
        self.app = app
        self.recordingStart = recordingStart
        file = Mutex(SpeakerFile(folder: folder))
        self.setMuted = setMuted
    }

    func start() {
        Self.queue.async { self.startTimer() }
    }

    /// Returns at once. Nothing is written to the folder of the recording after it.
    func stop() {
        file.withLock { $0 = nil }
        Self.queue.async { self.end() }
    }

    static func finishBeforeQuit(_ reader: CallReader?) {
        reader?.stop()
        let lastTurn = DispatchWorkItem {}
        queue.async(execute: lastTurn)
        if lastTurn.wait(timeout: .now() + quitLimit) == .timedOut {
            logger.error("The meeting app did not answer before the app quit")
        }
    }

    private var isStopped: Bool {
        file.withLock { $0 == nil }
    }

    private func startTimer() {
        guard !isStopped, AXIsProcessTrusted() else { return }
        // Set on the system-wide element, the timeout holds for every element.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), Self.messagingTimeout)
        let timer = DispatchSource.makeTimerSource(queue: Self.queue)
        timer.schedule(deadline: .now(), repeating: Self.searchInterval, leeway: Self.timerLeeway)
        timer.setEventHandler { self.read() }
        timer.resume()
        self.timer = timer
    }

    private func end() {
        timer?.cancel()
        timer = nil
        windows.closePageTrees()
    }

    private func read() {
        guard !isStopped else { return }
        let time = Date().timeIntervalSince(recordingStart)
        if app == .slack {
            let titles = (try? SlackWindows.titles()) ?? []
            store(slackCall.reading(of: titles, at: time))
            return
        }
        let wasSearching = !windows.hasFoundCall
        let people = readPeople()
        guard windows.hasFoundCall else { return }
        try? windows.readTabs()
        setMuted(windows.isMuted ?? false)
        if wasSearching {
            timer?.schedule(
                deadline: .now() + Self.readInterval, repeating: Self.readInterval, leeway: Self.timerLeeway)
        }
        guard app == .chrome else { return }
        store(
            SpeakerReading(
                time: time,
                people: people,
                meetCode: windows.meetCode,
                isMuted: windows.isMuted,
                soundTabTitle: windows.tabLabels.lazy.compactMap(ChromeTab.soundTitle).first))
    }

    private func store(_ reading: SpeakerReading) {
        do {
            try file.withLock { try $0?.add(reading) }
        } catch {
            logger.error("Speaker names were not stored: \(error, privacy: .public)")
            end()
            setMuted(false)
        }
    }

    private func readPeople() -> CallPeople? {
        guard let elements = try? windows.visibleElements() else { return nil }
        let knownOwnNames = elements.reduce(into: ownNames) { $0.formUnion($1.ownNames) }
        let people = CallPeople(tiles: elements.flatMap(\.tiles), ownNames: knownOwnNames)
        ownNames = people.ownNames
        return people
    }
}
