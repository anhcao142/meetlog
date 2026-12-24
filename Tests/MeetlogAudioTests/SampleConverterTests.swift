import CoreAudio
import Testing

@testable import MeetlogAudio

private func withBufferList<Result>(
    _ channels: [[Float]],
    channelsPerBuffer: Int,
    _ body: (UnsafeMutableAudioBufferListPointer) throws -> Result
) rethrows -> Result {
    let buffers = AudioBufferList.allocate(maximumBuffers: channels.count)
    defer { buffers.unsafeMutablePointer.deallocate() }
    var storage: [UnsafeMutableBufferPointer<Float>] = []
    defer {
        for copy in storage {
            copy.deallocate()
        }
    }
    for (index, channel) in channels.enumerated() {
        let copy = UnsafeMutableBufferPointer<Float>.allocate(capacity: channel.count)
        _ = copy.initialize(from: channel)
        storage.append(copy)
        buffers[index] = AudioBuffer(copy, numberOfChannels: channelsPerBuffer)
    }
    return try body(buffers)
}

private func mixed(_ channels: [[Float]], channelsPerBuffer: Int) -> [Float] {
    withBufferList(channels, channelsPerBuffer: channelsPerBuffer) { buffers in
        var mono = [Float](repeating: .nan, count: buffers.frameCount)
        mono.withUnsafeMutableBufferPointer { buffers.mixDown(from: 0, into: $0) }
        return mono
    }
}

struct SampleConverterTests {
    @Test func interleavedChannelsAreAveraged() {
        #expect(mixed([[1, 0, 0.5, -0.5, 0.25, 0.75]], channelsPerBuffer: 2) == [0.5, 0, 0.5])
    }

    @Test func separateChannelsAreAveraged() {
        #expect(mixed([[1, 0.5, 0.25], [0, -0.5, 0.75]], channelsPerBuffer: 1) == [0.5, 0, 0.5])
    }

    @Test func oneChannelIsUnchanged() {
        #expect(mixed([[0.1, -0.2, 0.3]], channelsPerBuffer: 1) == [0.1, -0.2, 0.3])
    }

    @Test(arguments: [0, -48_000, .nan, .infinity])
    func invalidSampleRateIsRefused(sampleRate: Double) {
        #expect(throws: AudioCaptureError.self) { try SampleConverter(sampleRate: sampleRate) }
    }

    @Test(arguments: [(8_000.0, 4_096), (48_000.0, 16_384)])
    func largeBufferIsConvertedAtOnce(sampleRate: Double, frameCount: Int) throws {
        let converter = try SampleConverter(sampleRate: sampleRate)
        var samples: [Int16] = []
        try withBufferList([[Float](repeating: 0.5, count: frameCount)], channelsPerBuffer: 1) { buffers in
            try converter.convert(buffers, appendingTo: &samples)
        }

        let expectedCount = Double(frameCount) * 16_000 / sampleRate
        #expect(abs(Double(samples.count) - expectedCount) <= 64)
    }

    @Test(arguments: [
        (44_100.0, 441), (48_000.0, 480), (24_000.0, 240), (16_000.0, 160), (8_000.0, 4_096), (48_000.0, 16_384),
    ])
    func stereoSineKeepsItsLengthAndFrequency(sampleRate: Double, frameCount: Int) throws {
        let converter = try SampleConverter(sampleRate: sampleRate)
        let frequency = 440.0
        let pieceCount = Int((2 * sampleRate / Double(frameCount)).rounded(.up))
        var samples: [Int16] = []
        for piece in 0..<pieceCount {
            var interleaved: [Float] = []
            for frame in 0..<frameCount {
                let time = Double(piece * frameCount + frame) / sampleRate
                let value = Float(0.5 * sin(2 * .pi * frequency * time))
                interleaved += [value, value]
            }
            try withBufferList([interleaved], channelsPerBuffer: 2) { buffers in
                try converter.convert(buffers, appendingTo: &samples)
            }
        }
        try converter.finish(appendingTo: &samples)

        let expectedCount = Double(pieceCount * frameCount) * 16_000 / sampleRate
        #expect(abs(Double(samples.count) - expectedCount) <= 16)
        try #require(samples.count > 31_000)
        let steady = samples[1_000..<31_000]
        let crossings = zip(steady, steady.dropFirst()).count { $0 < 0 && $1 >= 0 }
        #expect(abs(Double(crossings) - frequency * 30_000 / 16_000) <= 1)
        let largest = try #require(steady.map { abs(Int($0)) }.max())
        #expect(abs(largest - 16_384) < 200)
        let largestStep = zip(steady, steady.dropFirst()).map { abs(Int($1) - Int($0)) }.max()
        let sineStep = 16_384 * 2 * Double.pi * frequency / 16_000
        #expect(Double(try #require(largestStep)) < sineStep * 1.05)
    }
}
