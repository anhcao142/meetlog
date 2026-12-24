import Foundation
import MeetlogCore
import MeetlogSpeech
import Testing

struct TranscriptStoreTests {
    private let segments = [Segment(speaker: .me, start: 0, end: 1.5, text: "Hello.")]

    private func save(in folder: URL) throws -> URL {
        try TranscriptStore.save(segments, info: sampleInfo, in: folder, timeZone: .gmt)
    }

    @Test func saveCreatesAPrivateFolderAndFile() async throws {
        try await withTemporaryFolder { root in
            let folder = root.appending(path: "Transcripts", directoryHint: .isDirectory)

            let file = try save(in: folder)

            #expect(try permissions(of: folder) == 0o700)
            #expect(try permissions(of: file) == 0o600)
            #expect(file.lastPathComponent == Transcript.fileName(sampleInfo, timeZone: .gmt))
            let document = Transcript.document(segments, info: sampleInfo, timeZone: .gmt)
            #expect(try String(contentsOf: file, encoding: .utf8) == document)
        }
    }

    @Test func saveNeverOverwrites() async throws {
        try await withTemporaryFolder { folder in
            let first = try save(in: folder)
            try Data("edited by the user".utf8).write(to: first)

            let second = try save(in: folder)
            let third = try save(in: folder)

            let baseName = first.deletingPathExtension().lastPathComponent
            #expect(second.lastPathComponent == "\(baseName) 2.txt")
            #expect(third.lastPathComponent == "\(baseName) 3.txt")
            #expect(try String(contentsOf: first, encoding: .utf8) == "edited by the user")
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            #expect(names.count == 3)
        }
    }

    @Test func saveKeepsThePermissionsOfAnExistingFolder() async throws {
        try await withTemporaryFolder { folder in
            let path = folder.path(percentEncoded: false)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)

            _ = try save(in: folder)

            #expect(try permissions(of: folder) == 0o755)
        }
    }

    @Test func saveThrowsWhenTheFolderCannotBeWritten() async throws {
        try await withTemporaryFolder { folder in
            let path = folder.path(percentEncoded: false)
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)

            #expect(throws: (any Error).self) { try save(in: folder) }
        }
    }

    @Test(arguments: [[], [Segment(speaker: .others, start: 0, end: 1, text: " \n")]])
    func saveSaysThatNoSpeechWasFound(segments: [Segment]) async throws {
        try await withTemporaryFolder { folder in
            let file = try TranscriptStore.save(segments, info: sampleInfo, in: folder, timeZone: .gmt)

            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text == "Zoom, 2027-01-15 08:00\n\nNo speech was found.\n")
        }
    }
}
