import Foundation
import MeetlogCore
import MeetlogSpeech

@MainActor
final class Recording {
    static let shortDuration: TimeInterval = 60
    private static let silenceLimit: TimeInterval = 120

    let info: RecordingInfo
    let folder: RecordingFolder
    let captures: MeetingCaptures?
    let speakerReader: SpeakerReader?
    let liveJob: TranscriptionJob
    private(set) var hasStartedTranscription = false
    private(set) var hasLiveTranscriptFailed = false
    private var end: Date?

    init(info: RecordingInfo, folder: RecordingFolder, captures: MeetingCaptures, speakerReader: SpeakerReader?) {
        self.info = info
        self.folder = folder
        self.captures = captures
        self.speakerReader = speakerReader
        liveJob = TranscriptionJob(folder: folder)
    }

    init(unfinished folder: RecordingFolder) throws {
        info = try folder.info()
        self.folder = folder
        captures = nil
        speakerReader = nil
        end = info.start + Self.audioDuration(of: folder)
        liveJob = TranscriptionJob(folder: folder)
    }

    var duration: TimeInterval { (end ?? Date()).timeIntervalSince(info.start) }

    var problem: Problem? {
        if hasLiveTranscriptFailed { return .liveTranscriptStopped }
        return isMissingOthers(after: Self.silenceLimit) ? .othersSilentSoFar : nil
    }

    func startTranscription() {
        guard !hasStartedTranscription else { return }
        hasStartedTranscription = true
        Task {
            do {
                _ = try await liveJob.result()
            } catch {
                hasLiveTranscriptFailed = true
            }
        }
    }

    func stopCaptures() async -> Problem? {
        guard let captures else { return nil }
        end = Date()
        await captures.stop()
        if let captureProblem = captures.problem { return captureProblem }
        return isMissingOthers(after: Self.shortDuration) ? .othersWereSilent : nil
    }

    private func isMissingOthers(after limit: TimeInterval) -> Bool {
        guard let captures else { return false }
        return !captures.others.heardSound && duration > limit
    }

    private static func audioDuration(of folder: RecordingFolder) -> TimeInterval {
        let sizes = [folder.meFile, folder.othersFile].map { file in
            (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return TimeInterval(sizes.max() ?? 0) / TimeInterval(PCMFormat.sampleRate * PCMFormat.bytesPerSample)
    }
}
