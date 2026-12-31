import AVFoundation
import MeetlogCore
import Speech

struct AudioBufferUnavailable: Error {}

actor PCMReader {
    private static let maxReadSize = PCMFormat.sampleRate * PCMFormat.bytesPerSample

    private let file: URL
    private let isRecordingEnded: @Sendable () async -> Bool
    private var handle: FileHandle?
    private var offset: UInt64 = 0

    init(file: URL, isRecordingEnded: @escaping @Sendable () async -> Bool) {
        self.file = file
        self.isRecordingEnded = isRecordingEnded
    }

    func nextInput() async throws -> AnalyzerInput? {
        while true {
            // Asked before the read: bytes written between a read and the end of the recording would be lost.
            let isLastLook = await isRecordingEnded()
            let samples = try readSamples()
            if !samples.isEmpty {
                return AnalyzerInput(buffer: try makeBuffer(samples))
            }
            if isLastLook {
                return nil
            }
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    private func readSamples() throws -> Data {
        guard let handle = try openHandle() else { return Data() }
        try handle.seek(toOffset: offset)
        let bytes = try handle.read(upToCount: Self.maxReadSize) ?? Data()
        let samples = bytes.prefix(bytes.count - bytes.count % PCMFormat.bytesPerSample)
        offset += UInt64(samples.count)
        return samples
    }

    private func openHandle() throws -> FileHandle? {
        if let handle {
            return handle
        }
        do {
            handle = try FileHandle(forReadingFrom: file)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return nil
        }
        return handle
    }

    private func makeBuffer(_ samples: Data) throws -> AVAudioPCMBuffer {
        let format = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: Double(PCMFormat.sampleRate),
            channels: 1,
            interleaved: true
        )
        let frameCount = AVAudioFrameCount(samples.count / PCMFormat.bytesPerSample)
        guard
            let format,
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
            let channel = buffer.int16ChannelData?.pointee
        else {
            throw AudioBufferUnavailable()
        }
        buffer.frameLength = frameCount
        samples.copyBytes(to: UnsafeMutableRawBufferPointer(start: channel, count: samples.count))
        return buffer
    }
}
