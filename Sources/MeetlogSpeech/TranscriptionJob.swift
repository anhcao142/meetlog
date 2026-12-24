import Foundation
import MeetlogCore
import OSLog
import Speech

/// Transcribes a recording's two audio files into timestamped segments, either live during a meeting
/// or after it ends. Call recordingEnded once capture stops so the job finishes reading and returns
/// its final segments.
public actor TranscriptionJob {
    private static let logger = Logger(subsystem: "io.github.anhcao142.meetlog", category: "transcription")

    private let folder: RecordingFolder
    private var transcription: Task<[Segment], any Error>?
    private var isRecordingEnded = false
    private var isTranscriptionEnded = false
    private var finalSegments: [Segment] = []
    private var listeners: [UUID: AsyncStream<[Segment]>.Continuation] = [:]

    public init(folder: RecordingFolder) {
        self.folder = folder
    }

    public func start() {
        _ = startedTranscription()
    }

    public func recordingEnded() {
        isRecordingEnded = true
    }

    public func segments() -> AsyncStream<[Segment]> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: [Segment].self,
            bufferingPolicy: .bufferingNewest(1)
        )
        continuation.yield(finalSegments)
        guard !isTranscriptionEnded else {
            continuation.finish()
            return stream
        }
        let listenerID = UUID()
        listeners[listenerID] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeListener(listenerID) }
        }
        return stream
    }

    public func result() async throws -> [Segment] {
        let transcription = startedTranscription()
        return try await withTaskCancellationHandler {
            try await transcription.value
        } onCancel: {
            transcription.cancel()
        }
    }

    private func startedTranscription() -> Task<[Segment], any Error> {
        if let transcription {
            return transcription
        }
        let newTranscription = Task(priority: .utility) { try await transcribeBothFiles() }
        transcription = newTranscription
        return newTranscription
    }

    private func transcribeBothFiles() async throws -> [Segment] {
        defer { endListeners() }
        try await SpeechModel.installIfNeeded()
        try await withThrowingTaskGroup { group in
            group.addTask { try await self.transcribe(self.folder.meFile, speaker: .me) }
            group.addTask { try await self.transcribe(self.folder.othersFile, speaker: .others) }
            try await group.waitForAll()
        }
        // The results also end without an error when the job is cancelled.
        try Task.checkCancellation()
        return finalSegments
    }

    private func transcribe(_ file: URL, speaker: Speaker) async throws {
        let transcriber = SpeechModel.makeTranscriber()
        let reader = PCMReader(file: file) { await self.isRecordingEnded }
        do {
            try await withThrowingTaskGroup { group in
                group.addTask {
                    try await Self.analyze(reader, with: transcriber)
                }
                group.addTask {
                    try await self.collectSegments(from: transcriber, speaker: speaker)
                    return true
                }
                for try await hasAudio in group where !hasAudio {
                    // The results of an analyzer that got no input never end, not even after cancelAndFinishNow.
                    group.cancelAll()
                }
            }
        } catch {
            Self.logger.error("Transcription of \(speaker.rawValue, privacy: .public) stopped: \(error)")
            throw error
        }
    }

    private static func analyze(_ reader: PCMReader, with transcriber: SpeechTranscriber) async throws -> Bool {
        let analyzer = SpeechAnalyzer(
            modules: [transcriber],
            options: .init(priority: .utility, modelRetention: .whileInUse)
        )
        do {
            let input = AsyncThrowingStream { try await reader.nextInput() }
            let lastSampleTime = try await analyzer.analyzeSequence(input)
            // On cancellation analyzeSequence returns early and does not throw.
            try Task.checkCancellation()
            guard let lastSampleTime else {
                await analyzer.cancelAndFinishNow()
                return false
            }
            try await analyzer.finalizeAndFinish(through: lastSampleTime)
            return true
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    private func collectSegments(from transcriber: SpeechTranscriber, speaker: Speaker) async throws {
        for try await result in transcriber.results {
            let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            add(
                Segment(
                    speaker: speaker,
                    start: result.range.start.seconds,
                    end: result.range.end.seconds,
                    text: text
                ))
        }
    }

    private func add(_ segment: Segment) {
        let index = finalSegments.firstIndex { $0.start > segment.start } ?? finalSegments.endIndex
        finalSegments.insert(segment, at: index)
        for listener in listeners.values {
            listener.yield(finalSegments)
        }
    }

    private func endListeners() {
        isTranscriptionEnded = true
        for listener in listeners.values {
            listener.finish()
        }
        listeners.removeAll()
    }

    private func removeListener(_ listenerID: UUID) {
        listeners[listenerID] = nil
    }
}
