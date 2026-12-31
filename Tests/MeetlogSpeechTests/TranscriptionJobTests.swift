import AVFoundation
import Foundation
import MeetlogCore
import MeetlogSpeech
import Speech
import Testing

private func isModelInstalled() async -> Bool {
    // AssetInventory.status is not .installed until this process holds a reservation, even with the model on disk.
    await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == "en-US" }
}

private func speak(_ text: String) async throws -> Data {
    try await withTemporaryFolder { folder in
        let wav = folder.appending(path: "clip.wav")
        let say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = ["-o", wav.path(percentEncoded: false), "--data-format=LEI16@16000", text]
        try say.run()
        say.waitUntilExit()
        try #require(say.terminationStatus == 0)

        let file = try AVAudioFile(forReading: wav, commonFormat: .pcmFormatInt16, interleaved: true)
        try #require(file.processingFormat.sampleRate == Double(PCMFormat.sampleRate))
        let frameCount = AVAudioFrameCount(file.length)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount))
        try file.read(into: buffer)
        let channel = try #require(buffer.int16ChannelData?.pointee)
        return Data(bytes: channel, count: Int(buffer.frameLength) * PCMFormat.bytesPerSample)
    }
}

private func words(of speaker: Speaker, in segments: [Segment]) -> String {
    segments.filter { $0.speaker == speaker }.map(\.text).joined(separator: " ")
}

@Suite(
    .serialized,
    .timeLimit(.minutes(1)),
    .enabled("The en-US speech model is not installed") { await isModelInstalled() }
)
struct TranscriptionJobTests {
    private func transcribe(_ folder: RecordingFolder) async throws -> [Segment] {
        let job = TranscriptionJob(folder: folder)
        await job.start()
        await job.recordingEnded()
        return try await job.result()
    }

    @Test func bothFilesGiveSegmentsOfTheirSpeaker() async throws {
        let refund = try await speak("The customer asked for a refund.")
        let release = try await speak("The mobile release is next week.")
        try await withTemporaryFolder { root in
            let folder = try RecordingFolder.create(in: root, info: sampleInfo)
            let silence = Data(count: 3 * PCMFormat.sampleRate * PCMFormat.bytesPerSample)
            try refund.write(to: folder.meFile)
            try (silence + release).write(to: folder.othersFile)

            let job = TranscriptionJob(folder: folder)
            let live = await job.segments()
            let secondLive = await job.segments()
            await job.start()
            await job.start()
            await job.recordingEnded()
            let segments = try await job.result()

            #expect(words(of: .me, in: segments).contains("refund"))
            #expect(!words(of: .me, in: segments).contains("release"))
            #expect(words(of: .others, in: segments).contains("release"))
            #expect(!words(of: .others, in: segments).contains("refund"))
            #expect(segments.map(\.start) == segments.map(\.start).sorted())
            let releaseEnd = try #require(segments.last { $0.speaker == .others }?.end)
            #expect(releaseEnd > 3.5)
            let duration =
                Double(silence.count + release.count) / Double(PCMFormat.sampleRate * PCMFormat.bytesPerSample)
            #expect(releaseEnd <= duration + 0.1)

            for stream in [live, secondLive, await job.segments()] {
                var last: [Segment] = []
                for await list in stream {
                    last = list
                }
                #expect(last == segments)
            }
        }
    }

    @Test func growingFileGivesTheSameWordsAsTheCompleteFile() async throws {
        let clip = try await speak(
            "Good morning everyone. The deployment is finished. We will talk about the budget on Friday.")
        try await withTemporaryFolder { root in
            let complete = try RecordingFolder.create(in: root, info: sampleInfo)
            try clip.write(to: complete.meFile)
            let expected = try await transcribe(complete)

            let growing = try RecordingFolder.create(in: root, info: sampleInfo)
            let job = TranscriptionJob(folder: growing)
            await job.start()
            try await Task.sleep(for: .milliseconds(200))
            try Data().write(to: growing.meFile)
            let writer = try FileHandle(forWritingTo: growing.meFile)
            let pieceSize = clip.count / 5 | 1
            for start in stride(from: 0, to: clip.count, by: pieceSize) {
                try writer.write(contentsOf: clip[start..<min(start + pieceSize, clip.count)])
                try await Task.sleep(for: .milliseconds(300))
            }
            try writer.close()
            await job.recordingEnded()
            let segments = try await job.result()

            #expect(words(of: .me, in: expected).contains("budget"))
            #expect(words(of: .me, in: segments) == words(of: .me, in: expected))
        }
    }

    @Test func emptyAndMissingFilesGiveNoSegments() async throws {
        try await withTemporaryFolder { root in
            let folder = try RecordingFolder.create(in: root, info: sampleInfo)
            try Data().write(to: folder.meFile)

            #expect(try await transcribe(folder).isEmpty)
        }
    }

    @Test func oddTrailingByteIsIgnored() async throws {
        let clip = try await speak("The client asked for a report.")
        try await withTemporaryFolder { root in
            let folder = try RecordingFolder.create(in: root, info: sampleInfo)
            try (clip + Data([7])).write(to: folder.meFile)
            try Data([7]).write(to: folder.othersFile)

            let segments = try await transcribe(folder)

            #expect(words(of: .me, in: segments).contains("report"))
            #expect(words(of: .others, in: segments).isEmpty)
        }
    }

    @Test func oneUnreadableFileFailsTheJob() async throws {
        let clip = try await speak("The client asked for a report.")
        try await withTemporaryFolder { root in
            let folder = try RecordingFolder.create(in: root, info: sampleInfo)
            try clip.write(to: folder.meFile)
            try clip.write(to: folder.othersFile)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0], ofItemAtPath: folder.othersFile.path(percentEncoded: false))

            await #expect(throws: CocoaError.self) { try await transcribe(folder) }
        }
    }

    @Test func cancellingTheReaderOfTheResultStopsTheJob() async throws {
        try await withTemporaryFolder { root in
            let folder = try RecordingFolder.create(in: root, info: sampleInfo)
            try Data(count: 64_000).write(to: folder.meFile)
            let job = TranscriptionJob(folder: folder)
            let live = await job.segments()
            let waiting = Task { try await job.result() }
            try await Task.sleep(for: .seconds(1))

            waiting.cancel()

            await #expect(throws: CancellationError.self) { try await waiting.value }
            for await _ in live {}
        }
    }
}
