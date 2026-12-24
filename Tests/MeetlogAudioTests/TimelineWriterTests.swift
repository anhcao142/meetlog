import AVFAudio
import Foundation
import Testing
@testable import MeetlogAudio

private let startHostTime = AVAudioTime.hostTime(forSeconds: 1_000)

private func hostTime(at seconds: Double) -> UInt64 {
    AVAudioTime.hostTime(forSeconds: 1_000 + seconds)
}

private func temporaryFile() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pcm")
}

private func samples(in file: URL) throws -> [Int16] {
    let data = try Data(contentsOf: file)
    return data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
}

private func append(_ value: Int16, count: Int, at seconds: Double, to writer: inout TimelineWriter) {
    let samples = [Int16](repeating: value, count: count)
    samples.withUnsafeBufferPointer { writer.append($0, hostTime: hostTime(at: seconds)) }
}

struct TimelineWriterTests {
    @Test func continuousSoundIsWrittenAsItIs() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        for index in 0..<250 {
            append(Int16(index + 1), count: 160, at: Double(index) / 100, to: &writer)
        }
        writer.close()

        let expected = (0..<250).flatMap { [Int16](repeating: Int16($0 + 1), count: 160) }
        #expect(try samples(in: file) == expected)
        #expect(writer.failure == nil)
    }

    @Test func gapIsFilledWithZeros() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        append(1, count: 160, at: 0, to: &writer)
        append(2, count: 160, at: 0.5, to: &writer)
        writer.close()

        let written = try samples(in: file)
        #expect(written.count == 8_160)
        #expect(written[160..<8_000].allSatisfy { $0 == 0 })
        #expect(written[8_000...].allSatisfy { $0 == 2 })
    }

    @Test func smallGapIsLeftAlone() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        append(1, count: 160, at: 0, to: &writer)
        append(2, count: 160, at: 0.09, to: &writer)
        writer.close()

        #expect(try samples(in: file).count == 320)
    }

    @Test func soundThatStartsLateIsPlacedAtItsTime() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        append(1, count: 160, at: 2, to: &writer)
        writer.close()

        let written = try samples(in: file)
        #expect(written.count == 32_160)
        #expect(written.firstIndex(of: 1) == 32_000)
    }

    @Test func overlapIsDroppedUntilTheFileMatchesAgain() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        append(1, count: 8_000, at: 0, to: &writer)
        for index in 0..<30 {
            append(2, count: 160, at: 0.305 + Double(index) / 100, to: &writer)
        }
        writer.close()

        let written = try samples(in: file)
        #expect(written.count == 9_680)
        #expect(written[..<8_000].allSatisfy { $0 == 1 })
        #expect(written[8_000...].allSatisfy { $0 == 2 })
    }

    @Test func smallOverlapIsKept() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        append(1, count: 1_600, at: 0, to: &writer)
        append(2, count: 160, at: 0.05, to: &writer)
        writer.close()

        #expect(try samples(in: file).count == 1_760)
    }

    @Test func soundFromBeforeTheStartIsDropped() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        append(1, count: 160, at: -0.5, to: &writer)
        append(2, count: 160, at: -0.005, to: &writer)
        append(3, count: 160, at: 0.005, to: &writer)
        writer.close()

        let expected = [Int16](repeating: 2, count: 80) + [Int16](repeating: 3, count: 160)
        #expect(try samples(in: file) == expected)
    }

    @Test func longGapIsFilled() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        append(1, count: 160, at: 0, to: &writer)
        append(2, count: 160, at: 600.0001, to: &writer)
        writer.close()

        let written = try samples(in: file)
        #expect(written.count == 9_600_162)
        #expect(written[160..<9_600_002].allSatisfy { $0 == 0 })
        #expect(written[9_600_002...].allSatisfy { $0 == 2 })
    }

    @Test func soundIsWrittenEverySecondAndTheRestOnClose() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        for index in 0..<150 {
            append(1, count: 160, at: Double(index) / 100, to: &writer)
        }
        #expect(try samples(in: file).count == 16_000)

        writer.close()
        #expect(try samples(in: file).count == 24_000)
    }

    @Test func fileIsReadableByTheOwnerOnly() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        var writer = try TimelineWriter(file: file, startHostTime: startHostTime)
        writer.close()

        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
    }

    @Test func existingFileIsNotOverwritten() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        try Data([1, 2]).write(to: file)

        #expect(throws: POSIXError.self) { try TimelineWriter(file: file, startHostTime: startHostTime) }
        #expect(try Data(contentsOf: file) == Data([1, 2]))
    }
}
