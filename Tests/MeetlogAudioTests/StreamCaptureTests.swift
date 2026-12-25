import AVFAudio
import Foundation
import Testing
@testable import MeetlogAudio
@testable import MeetlogCore

private let absentApp = MeetingApp(name: "Not running", bundleIDPrefixes: ["test.not-running"], hasCallMarker: false)
private let startHostTime = AVAudioTime.hostTime(forSeconds: 1_000)

struct StreamCaptureTests {
    @Test(arguments: [StreamCapture.Source.app(absentApp), .microphone(of: absentApp)])
    func captureWaitsForAnAppThatIsNotRunning(source: StreamCapture.Source) throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pcm")
        defer { try? FileManager.default.removeItem(at: file) }
        let capture = StreamCapture(source: source, file: file, startHostTime: mach_absolute_time())

        try capture.start()
        Thread.sleep(forTimeInterval: 0.3)
        capture.stop()
        capture.stop()

        #expect(capture.failure == nil)
        #expect(!capture.heardSound)
        #expect(try Data(contentsOf: file).isEmpty)
    }

    @Test func soundOfAMutedMicrophoneIsNotWritten() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pcm")
        defer { try? FileManager.default.removeItem(at: file) }
        let capture = try startedCapture(file: file)

        try record(from: 0, to: 1, with: capture)
        capture.setMuted(true)
        try record(from: 1, to: 3, with: capture)
        capture.setMuted(false)
        try record(from: 3, to: 4, with: capture)
        capture.stop()

        let written = try samples(in: file)
        #expect(abs(written.count - 64_000) <= 64)
        #expect(written[1_000..<15_900].allSatisfy { $0 > 10_000 })
        #expect(written[16_100..<47_900].allSatisfy { $0 == 0 })
        #expect(written[48_100..<63_000].allSatisfy { $0 > 10_000 })
        #expect(capture.failure == nil)
    }

    @Test func fileEndsAtTheMuteWhenTheRecordingEndsMuted() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pcm")
        defer { try? FileManager.default.removeItem(at: file) }
        let capture = try startedCapture(file: file)

        try record(from: 0, to: 1, with: capture)
        capture.setMuted(true)
        try record(from: 1, to: 3, with: capture)
        capture.stop()

        #expect(abs(try samples(in: file).count - 16_000) <= 64)
        #expect(capture.failure == nil)
    }

    @Test func watchdogSeesTheBuffersOfAMutedMicrophone() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pcm")
        defer { try? FileManager.default.removeItem(at: file) }
        let capture = try startedCapture(file: file)
        capture.setMuted(true)
        capture.status.withLock {
            $0.gotBuffer = false
            $0.deviceError = AudioCaptureError.noSoundArriving
        }

        try record(from: 0, to: 1, with: capture)

        #expect(capture.status.withLock { $0.gotBuffer })
        #expect(capture.failure == nil)
        capture.stop()
        #expect(try Data(contentsOf: file).isEmpty)
    }

    private func startedCapture(file: URL) throws -> StreamCapture {
        let capture = StreamCapture(source: .microphone(of: absentApp), file: file, startHostTime: startHostTime)
        try capture.start()
        Thread.sleep(forTimeInterval: 0.3)
        try #require(capture.recorder).use(sampleRate: 48_000)
        return capture
    }

    private func record(from start: Int, to end: Int, with capture: StreamCapture) throws {
        for index in (start * 100)..<(end * 100) {
            withBufferList([[Float](repeating: 0.5, count: 480)], channelsPerBuffer: 1) { buffers in
                capture.record(buffers, hostTime: AVAudioTime.hostTime(forSeconds: 1_000 + Double(index) / 100))
            }
        }
    }

    @Test func startFailsWhenTheFileCannotBeMade() {
        let file = URL(filePath: "/nonexistent/\(UUID().uuidString).pcm")
        let capture = StreamCapture(source: .app(absentApp), file: file, startHostTime: mach_absolute_time())

        #expect(throws: POSIXError.self) { try capture.start() }
        #expect(capture.failure is POSIXError)
    }

    @MainActor @Test func watcherReportsOnceWhenItStarts() {
        var reports: [[AppActivity]] = []
        let watcher = MeetingAppWatcher { reports.append($0) }
        watcher.start()
        watcher.start()
        #expect(reports.count == 1)
    }
}
