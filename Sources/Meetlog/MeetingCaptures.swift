import Dispatch
import MeetlogAudio
import os

struct MeetingCaptures: Sendable {
    let microphone: StreamCapture
    let others: StreamCapture

    private static let queue = DispatchQueue(label: "io.github.anhcao142.meetlog.captures", qos: .userInitiated)

    var problem: Problem? {
        if microphone.failure != nil { return .microphoneFailed }
        if others.failure != nil { return .othersFailed }
        return nil
    }

    func start(onProblem: @escaping @MainActor (Problem) -> Void) {
        Self.queue.async {
            for capture in [microphone, others] {
                do {
                    try capture.start()
                } catch {
                    logger.error("Capture did not start: \(error, privacy: .public)")
                    Task { await onProblem(.recordingFailed) }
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

    static func finishBeforeQuit(_ captures: MeetingCaptures?) {
        queue.sync { captures?.stopBoth() }
    }

    private func stopBoth() {
        microphone.stop()
        others.stop()
    }
}
