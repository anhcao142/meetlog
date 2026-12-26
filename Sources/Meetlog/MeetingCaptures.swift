import Dispatch
import Foundation
import MeetlogAudio
import os

struct MeetingCaptures: Sendable {
    let microphone: StreamCapture
    let others: StreamCapture

    private static let queue = DispatchQueue(label: "io.github.anhcao142.meetlog.captures", qos: .userInitiated)

    var problem: Problem? {
        let failures = [microphone.failure, others.failure].compactMap { $0 }
        if failures.contains(where: { $0 is POSIXError || $0 is CocoaError }) { return .recordingFailed }
        if microphone.failure != nil { return .microphoneFailed }
        if others.failure != nil { return .othersFailed }
        return nil
    }

    func start() {
        Self.queue.async {
            for capture in [microphone, others] {
                do {
                    try capture.start()
                } catch {
                    logger.error("Capture did not start: \(error, privacy: .public)")
                }
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            Self.queue.async {
                stopBoth()
                continuation.resume()
            }
        }
    }

    /// Stops the active captures before the app quits and waits for any earlier stop work to finish.
    /// Accepts nil so a recording that just ended still finishes flushing its audio before exit.
    static func finishBeforeQuit(_ captures: MeetingCaptures?) {
        queue.sync { captures?.stopBoth() }
    }

    private func stopBoth() {
        microphone.stop()
        others.stop()
    }
}
