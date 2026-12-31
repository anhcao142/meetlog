import Foundation
import MeetlogCore
import MeetlogSpeech
import Testing

struct SpeakerFileTests {
    private func reading(_ time: TimeInterval, _ name: String) -> SpeakerReading {
        let tile = MeetTile(name: name, isSmall: false, meter: .sound, isLastSpeaker: false)
        return SpeakerReading(
            time: time, people: CallPeople(tiles: [tile], ownNames: ["Me Myself"]), meetCode: "abc-defg-hij")
    }

    private func unknown(_ time: TimeInterval, meetCode: String? = nil) -> SpeakerReading {
        SpeakerReading(time: time, people: nil, meetCode: meetCode)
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
            let readings = [reading(1, "Anna"), unknown(2), reading(3, "Ben")]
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
            try file.add(unknown(3))
            try file.add(unknown(3.5))
            try file.add(unknown(4.5))

            #expect(try SpeakerFile.readings(in: folder).map(\.time) == [0, 1.5, 2.75, 3, 4.5])
        }
    }

    @Test func writesAChangedCodeAtOnceWhileNobodyIsKnown() async throws {
        try await withFolder { folder in
            var file = SpeakerFile(folder: folder)
            let changes = [
                unknown(0, meetCode: "abc-defg-hij"),
                unknown(0.5),
                unknown(1, meetCode: "xyz-uvwx-rst"),
            ]

            for reading in changes {
                try file.add(reading)
            }
            try file.add(unknown(1.5, meetCode: "xyz-uvwx-rst"))

            #expect(try SpeakerFile.readings(in: folder) == changes)
        }
    }

    @Test func writesAChangedMuteOrTabAtOnce() async throws {
        try await withFolder { folder in
            var file = SpeakerFile(folder: folder)
            let changes = [
                SpeakerReading(time: 0, people: nil, meetCode: nil, isMuted: false),
                SpeakerReading(time: 0.5, people: nil, meetCode: nil, isMuted: true),
                SpeakerReading(time: 1, people: nil, meetCode: nil, isMuted: true, soundTabTitle: "Some video"),
            ]

            for reading in changes {
                try file.add(reading)
            }
            try file.add(
                SpeakerReading(time: 1.5, people: nil, meetCode: nil, isMuted: true, soundTabTitle: "Some video"))

            #expect(try SpeakerFile.readings(in: folder) == changes)
        }
    }

    @Test func writesAChangedWorkspaceAtOnce() async throws {
        try await withFolder { folder in
            var file = SpeakerFile(folder: folder)
            let changes = [
                SpeakerReading(time: 0, people: nil, meetCode: nil, workspace: "Example Team"),
                SpeakerReading(time: 0.5, people: nil, meetCode: nil, workspace: "Acme"),
                unknown(1),
            ]

            for reading in changes {
                try file.add(reading)
            }

            #expect(try SpeakerFile.readings(in: folder) == changes)
        }
    }

    @Test func linesWithoutCodeAreRead() async throws {
        try await withFolder { folder in
            let lines = """
                {"time":1,"people":{"ownNames":["Me Myself"],"otherNames":["Anna"]}}
                {"time":2}

                """
            try Data(lines.utf8).write(to: url(in: folder))

            let readings = try SpeakerFile.readings(in: folder)

            #expect(readings.map(\.time) == [1, 2])
            #expect(readings.map(\.people?.otherNames) == [["Anna"], nil])
            #expect(readings.map(\.meetCode) == [nil, nil])
            #expect(readings.map(\.isMuted) == [nil, nil])
            #expect(readings.map(\.soundTabTitle) == [nil, nil])
            #expect(readings.map(\.workspace) == [nil, nil])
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
