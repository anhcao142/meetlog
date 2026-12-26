import AVFAudio
import CoreAudio
import Foundation

final class SampleRecorder {
    private(set) var heardSound = false
    private var writer: TimelineWriter
    private var converter: SampleConverter?
    private var conversionError: (any Error)?
    private var samples: [Int16] = []
    private var endHostTime: UInt64 = 0

    var failure: (any Error)? { writer.failure ?? conversionError }

    init(file: URL, startHostTime: UInt64) throws {
        writer = try TimelineWriter(file: file, startHostTime: startHostTime)
    }

    func use(sampleRate: Double) throws {
        guard converter?.sampleRate != sampleRate else { return }
        drainConverter()
        converter = try SampleConverter(sampleRate: sampleRate)
    }

    func record(_ buffers: UnsafeMutableAudioBufferListPointer, hostTime: UInt64) {
        guard let converter else { return }
        let duration = Double(buffers.frameCount) / converter.sampleRate
        endHostTime = hostTime + AVAudioTime.hostTime(forSeconds: duration)
        write(at: hostTime) { try converter.convert(buffers, appendingTo: &$0) }
    }

    func finish() {
        drainConverter()
        writer.close()
    }

    private func drainConverter() {
        guard let converter else { return }
        write(at: endHostTime) { try converter.finish(appendingTo: &$0) }
        self.converter = nil
    }

    private func write(at hostTime: UInt64, convert: (inout [Int16]) throws -> Void) {
        samples.removeAll(keepingCapacity: true)
        do {
            try convert(&samples)
            conversionError = nil
        } catch {
            conversionError = error
        }
        if !heardSound {
            heardSound = samples.contains { $0 != 0 }
        }
        samples.withUnsafeBufferPointer { writer.append($0, hostTime: hostTime) }
    }
}
