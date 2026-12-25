import Foundation
import Testing
@testable import MeetlogAudio
@testable import MeetlogCore

private let absentApp = MeetingApp(name: "Not running", bundleIDPrefixes: ["test.not-running"], hasCallMarker: false)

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
