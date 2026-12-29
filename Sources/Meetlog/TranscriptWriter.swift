import Foundation
import MeetlogCore
import MeetlogSpeech
import os

@MainActor
final class TranscriptWriter {
    private(set) var failedRecordings: [Recording] = []
    private let transcriptsURL: URL
    private let onChange: () -> Void
    private let onProblem: (Problem) -> Void
    private var unwrittenCount = 0
    private var lastTurn: Task<Bool, Never>?
    private var isRetrying = false

    init(transcriptsURL: URL, onChange: @escaping () -> Void, onProblem: @escaping (Problem) -> Void) {
        self.transcriptsURL = transcriptsURL
        self.onChange = onChange
        self.onProblem = onProblem
    }

    var isWriting: Bool { unwrittenCount > 0 }

    func write(_ recording: Recording) {
        unwrittenCount += 1
        onChange()
        Task {
            if let problem = await recording.stopCaptures() {
                onProblem(problem)
            }
            if await writeTranscript(of: recording) {
                await retryFailedRecordings()
            } else {
                failedRecordings.append(recording)
            }
            unwrittenCount -= 1
            onChange()
        }
    }

    private func writeTranscript(of recording: Recording) async -> Bool {
        if recording.hasStartedTranscription {
            await recording.liveJob.recordingEnded()
            if await save(recording, from: recording.liveJob) { return true }
        }
        return await transcribeInTurn(recording)
    }

    private func retryFailedRecordings() async {
        guard !isRetrying else { return }
        isRetrying = true
        for recording in failedRecordings {
            if await transcribeInTurn(recording) {
                failedRecordings.removeAll { $0 === recording }
            }
        }
        isRetrying = false
    }

    private func transcribeInTurn(_ recording: Recording) async -> Bool {
        let previous = lastTurn
        let turn = Task {
            _ = await previous?.value
            let job = TranscriptionJob(folder: recording.folder)
            await job.recordingEnded()
            return await save(recording, from: job)
        }
        lastTurn = turn
        return await turn.value
    }

    private func save(_ recording: Recording, from job: TranscriptionJob) async -> Bool {
        do {
            let segments = try await job.result()
            let isEmptyAndShort = segments.isEmpty && recording.duration < Recording.shortDuration
            if !isEmptyAndShort {
                let info = recording.info
                let readings = await Self.readings(in: recording.folder)
                let event = await MeetingCalendar.event(
                    for: info, end: info.start + recording.duration, meetCode: SpeakerReading.meetCode(in: readings))
                let editedSegments = await Self.edited(segments, info: info, readings: readings)
                var folder = transcriptsURL
                var title = event?.title
                if let companies = await companies() {
                    let workspace = SpeakerReading.workspace(in: readings)
                    let folderName = companies.folderName(for: info, event: event, workspace: workspace)
                    folder.append(path: folderName, directoryHint: .isDirectory)
                    title = event.flatMap { companies.title(for: info, event: $0, workspace: workspace) }
                }
                title = SlackCall.title(for: info, event: event, eventTitle: title, readings: readings)
                _ = try TranscriptStore.save(
                    editedSegments, info: info, title: title, in: folder, timeZone: .current)
            }
        } catch {
            // The full error can hold the file path, and with it the title of the calendar event.
            let failure = error as NSError
            logger.error(
                "Transcript was not written: \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
            return false
        }
        do {
            try recording.folder.delete()
        } catch {
            logger.error("Audio was not deleted: \(error, privacy: .public)")
            onProblem(.audioKept)
        }
        return true
    }

    private func companies() async -> CompanyList? {
        do {
            return try await Self.companies(in: transcriptsURL)
        } catch {
            // The full error can hold what the file says.
            let failure = error as NSError
            logger.error(
                "Companies were not read: \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
            onProblem(.companiesUnreadable)
            return nil
        }
    }

    @concurrent
    private nonisolated static func companies(in folder: URL) async throws -> CompanyList? {
        try CompanyFile.companies(in: folder)
    }

    @concurrent
    nonisolated static func readings(in folder: RecordingFolder) async -> [SpeakerReading] {
        do {
            return try SpeakerFile.readings(in: folder)
        } catch {
            logger.error("Speaker names were not read: \(error, privacy: .public)")
            return []
        }
    }

    @concurrent
    private nonisolated static func edited(
        _ segments: [Segment], info: RecordingInfo, readings: [SpeakerReading]
    ) async -> [Segment] {
        let segmentsAndNotes = TabSound.replacedByNotes(
            in: segments, readings: readings, start: info.start, timeZone: .current)
        return SpeakerNames.named(segmentsAndNotes, readings: readings)
    }
}
