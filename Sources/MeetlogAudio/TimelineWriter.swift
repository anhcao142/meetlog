import AVFAudio
import Foundation
import MeetlogCore

/// Writes PCM samples to a file positioned by their host time relative to the recording start.
/// Inserts silence across gaps and skips overlapping samples so the file stays aligned with real time.
struct TimelineWriter {
    private static let tolerance = PCMFormat.sampleRate / 10
    private static let silence = Data(count: 64 * 1024)

    private(set) var failure: (any Error)?
    private let handle: FileHandle
    private let startHostTime: UInt64
    private var pending: [Int16] = []
    private var writtenCount = 0
    private var resumePosition = 0
    private var retryPosition = Int.min

    init(file: URL, startHostTime: UInt64) throws {
        let descriptor = open(file.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        self.startHostTime = startHostTime
    }

    mutating func append(_ samples: UnsafeBufferPointer<Int16>, hostTime: UInt64) {
        let position = position(of: hostTime)
        guard position >= retryPosition else { return }

        let end = writtenCount + pending.count
        if end - position > Self.tolerance {
            resumePosition = end
        }
        let droppedCount = max(0, resumePosition - position)
        guard droppedCount < samples.count else { return }
        resumePosition = 0

        do {
            let keptPosition = position + droppedCount
            if keptPosition - end > Self.tolerance {
                try fillWithSilence(until: keptPosition)
            }
            pending.append(contentsOf: samples[droppedCount...])
            if pending.count >= PCMFormat.sampleRate {
                try flush()
            }
        } catch {
            fail(with: error)
            retryPosition = position + PCMFormat.sampleRate
        }
    }

    mutating func close() {
        do {
            try flush()
        } catch {
            fail(with: error)
        }
        do {
            try removePartialWrite()
            try handle.close()
        } catch {
            fail(with: error)
        }
    }

    private func position(of hostTime: UInt64) -> Int {
        let isBeforeStart = hostTime < startHostTime
        let distance = isBeforeStart ? startHostTime - hostTime : hostTime - startHostTime
        let count = Int((AVAudioTime.seconds(forHostTime: distance) * Double(PCMFormat.sampleRate)).rounded())
        return isBeforeStart ? -count : count
    }

    private mutating func fillWithSilence(until position: Int) throws {
        try flush()
        while writtenCount < position {
            let byteCount = (position - writtenCount) * PCMFormat.bytesPerSample
            try write(Self.silence.prefix(byteCount))
        }
    }

    private mutating func flush() throws {
        guard !pending.isEmpty else { return }
        try pending.withUnsafeBytes { try write($0) }
        pending.removeAll(keepingCapacity: true)
    }

    private mutating func write(_ bytes: some DataProtocol) throws {
        try removePartialWrite()
        try handle.write(contentsOf: bytes)
        writtenCount += bytes.count / PCMFormat.bytesPerSample
        failure = nil
    }

    // A failed write can leave a part of its bytes in the file.
    private func removePartialWrite() throws {
        guard failure != nil else { return }
        try handle.truncate(atOffset: UInt64(writtenCount * PCMFormat.bytesPerSample))
    }

    private mutating func fail(with error: any Error) {
        failure = error
        pending.removeAll(keepingCapacity: true)
    }
}
