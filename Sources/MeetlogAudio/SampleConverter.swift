import AVFAudio
import CoreAudio
import MeetlogCore

extension UnsafeMutableAudioBufferListPointer {
    var frameCount: Int {
        let counts = filter { $0.mData != nil && $0.mNumberChannels > 0 }.map {
            Int($0.mDataByteSize) / MemoryLayout<Float>.size / Int($0.mNumberChannels)
        }
        return counts.min() ?? 0
    }

    func mixDown(from start: Int, into mono: UnsafeMutableBufferPointer<Float>) {
        mono.update(repeating: 0)
        var totalChannelCount = 0
        for buffer in self {
            guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let channelCount = Int(buffer.mNumberChannels)
            totalChannelCount += channelCount
            for channel in 0..<channelCount {
                for frame in mono.indices {
                    mono[frame] += samples[(start + frame) * channelCount + channel]
                }
            }
        }
        guard totalChannelCount > 1 else { return }
        for frame in mono.indices {
            mono[frame] /= Float(totalChannelCount)
        }
    }
}

final class SampleConverter {
    // AVAudioConverter works in blocks of about 4,096 frames. From a larger input it holds back the frames after
    // the last full block until the next call, so the input goes in smaller pieces.
    private static let pieceFrameCount = 1_024

    let sampleRate: Double
    private let converter: AVAudioConverter
    private let input: AVAudioPCMBuffer
    private let output: AVAudioPCMBuffer

    init(sampleRate: Double) throws {
        guard sampleRate.isFinite, sampleRate > 0 else { throw AudioCaptureError.unsupportedFormat }
        guard
            let inputFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sampleRate,
                channels: 1,
                interleaved: false
            ),
            let outputFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: Double(PCMFormat.sampleRate),
                channels: 1,
                interleaved: true
            ),
            let converter = AVAudioConverter(from: inputFormat, to: outputFormat),
            let input = AVAudioPCMBuffer(
                pcmFormat: inputFormat,
                frameCapacity: AVAudioFrameCount(Self.pieceFrameCount)
            ),
            let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: 4_096)
        else { throw AudioCaptureError.unsupportedFormat }
        self.sampleRate = sampleRate
        self.converter = converter
        self.input = input
        self.output = output
    }

    func convert(
        _ buffers: UnsafeMutableAudioBufferListPointer,
        appendingTo samples: inout [Int16]
    ) throws {
        let frameCount = buffers.frameCount
        guard let channel = input.floatChannelData?[0] else { throw AudioCaptureError.unsupportedFormat }
        for start in stride(from: 0, to: frameCount, by: Self.pieceFrameCount) {
            let count = min(Self.pieceFrameCount, frameCount - start)
            buffers.mixDown(from: start, into: UnsafeMutableBufferPointer(start: channel, count: count))
            input.frameLength = AVAudioFrameCount(count)
            try run(input: input, whenEmpty: .noDataNow, appendingTo: &samples)
        }
    }

    func finish(appendingTo samples: inout [Int16]) throws {
        try run(input: nil, whenEmpty: .endOfStream, appendingTo: &samples)
    }

    private func run(
        input: AVAudioPCMBuffer?,
        whenEmpty: AVAudioConverterInputStatus,
        appendingTo samples: inout [Int16]
    ) throws {
        // convert(to:error:withInputFrom:) calls the block only before it returns, on the same thread.
        nonisolated(unsafe) var next = input
        var status = AVAudioConverterOutputStatus.haveData
        while status == .haveData {
            var error: NSError?
            status = converter.convert(to: output, error: &error) { _, inputStatus in
                defer { next = nil }
                inputStatus.pointee = next == nil ? whenEmpty : .haveData
                return next
            }
            if status == .error {
                throw error ?? AudioCaptureError.unsupportedFormat
            }
            guard let channel = output.int16ChannelData?[0] else { throw AudioCaptureError.unsupportedFormat }
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        }
    }
}
