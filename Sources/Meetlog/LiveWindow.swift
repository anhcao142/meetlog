import AppKit
import MeetlogCore

@MainActor
final class LiveWindow: NSObject, NSWindowDelegate {
    let recording: Recording
    private let onClose: () -> Void
    private let window: NSWindow
    private let transcriptView = TranscriptView()
    private var following: Task<Void, Never>?

    init(recording: Recording, onClose: @escaping () -> Void) {
        self.recording = recording
        self.onClose = onClose
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true)
        super.init()
        window.title = "Meetlog: \(recording.info.appName)"
        window.isReleasedWhenClosed = false
        window.contentView = transcriptView
        window.delegate = self
        window.center()
        follow()
    }

    func show() {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        following?.cancel()
        onClose()
    }

    private func follow() {
        let start = recording.info.start
        following = Task { [job = recording.liveJob, transcriptView] in
            for await segments in await job.segments() {
                transcriptView.show(await Self.text(of: segments, start: start))
            }
        }
    }

    @concurrent
    private nonisolated static func text(of segments: [Segment], start: Date) async -> String {
        Transcript.lines(Transcript.withoutEcho(segments), start: start, timeZone: .current)
    }
}
