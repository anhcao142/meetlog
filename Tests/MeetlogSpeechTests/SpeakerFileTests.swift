import Foundation
import MeetlogCore
import MeetlogSpeech
import Testing

struct SpeakerFileTests {
    private func reading(_ time: TimeInterval, _ name: String) -> SpeakerReading {
        let tile = MeetTile(name: name, isOwn: false, meter: .sound, isLastSpeaker: false)
        return SpeakerReading(time: time, people: CallPeople(tiles: [tile], ownNames: ["Me Myself"]))
    }

    private func url(in folder: RecordingFolder) -> URL {
        folder.url.appending(path: "speakers.jsonl", directoryHint: .notDirectory)
    }

    private func withFolder(_ body: (RecordingFolder) throws -> Void) async throws {
        try await withTemporaryFolder { root in
            try body(try RecordingFolder.create(in: root, info: sampleInfo))
        }
    }

    @Test func readingsComeBackFromAPrivateFile() async throws {
        try await withFolder { folder in
            let readings = [reading(1, "Anna"), SpeakerReading(time: 2, people: nil), reading(3, "Ben")]
            var file = SpeakerFile(folder: folder)

            for reading in readings {
                try file.add(reading)
            }

            #expect(try SpeakerFile.readings(in: folder) == readings)
            #expect(try permissions(of: url(in: folder)) == 0o600)
            let text = try String(contentsOf: url(in: folder), encoding: .utf8)
            #expect(text.filter { $0 == "\n" }.count == readings.count)
        }
    }

    @Test func writesAChangeAtOnceAndTheSameAfterAWhile() async throws {
        try await withFolder { folder in
            var file = SpeakerFile(folder: folder)

            for time in [0, 0.5, 1, 1.5, 2, 2.5] {
                try file.add(reading(time, "Anna"))
            }
            try file.add(reading(2.75, "Ben"))
            try file.add(SpeakerReading(time: 3, people: nil))
            try file.add(SpeakerReading(time: 3.5, people: nil))
            try file.add(SpeakerReading(time: 4.5, people: nil))

            #expect(try SpeakerFile.readings(in: folder).map(\.time) == [0, 1.5, 2.75, 3, 4.5])
        }
    }

    @Test func cutLastLineIsSkipped() async throws {
        try await withFolder { folder in
            var file = SpeakerFile(folder: folder)
            try file.add(reading(1, "Anna"))
            try file.add(reading(2, "Ben"))
            let contents = try Data(contentsOf: url(in: folder))
            try contents.dropLast(10).write(to: url(in: folder))

            #expect(try SpeakerFile.readings(in: folder) == [reading(1, "Anna")])
        }
    }

    @Test func missingFileHasNoReadings() async throws {
        try await withFolder { folder in
            let readings = try SpeakerFile.readings(in: folder)

            #expect(readings.isEmpty)
        }
    }

    @Test func deletedFolderIsNotWrittenAgain() async throws {
        try await withFolder { folder in
            var file = SpeakerFile(folder: folder)
            try file.add(reading(1, "Anna"))

            try folder.delete()

            #expect(throws: (any Error).self) { try file.add(reading(2, "Ben")) }
            #expect(!FileManager.default.fileExists(atPath: folder.url.path(percentEncoded: false)))
        }
    }
}
