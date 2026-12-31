import Foundation
import MeetlogCore
import MeetlogSpeech
import Testing

struct TranscriptStoreTests {
    private let segments = [Segment(speaker: .me, start: 0, end: 1.5, text: "Hello.")]

    private func save(in folder: URL) throws -> URL {
        try TranscriptStore.save(segments, info: sampleInfo, title: nil, in: folder, timeZone: .gmt)
    }

    @Test func saveCreatesAPrivateFolderAndFile() async throws {
        try await withTemporaryFolder { root in
            let folder = root.appending(path: "Transcripts", directoryHint: .isDirectory)

            let file = try save(in: folder)

            #expect(try permissions(of: folder) == 0o700)
            #expect(try permissions(of: file) == 0o600)
            #expect(file.lastPathComponent == Transcript.fileName(sampleInfo, title: nil, timeZone: .gmt))
            let document = Transcript.document(segments, info: sampleInfo, title: nil, timeZone: .gmt)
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

    @Test func saveCreatesAPrivateCompanyFolder() async throws {
        try await withTemporaryFolder { root in
            let transcripts = root.appending(path: "Transcripts", directoryHint: .isDirectory)
            let company = transcripts.appending(path: "Acme", directoryHint: .isDirectory)

            _ = try save(in: company)

            #expect(try permissions(of: transcripts) == 0o700)
            #expect(try permissions(of: company) == 0o700)
        }
    }

    @Test func saveLooksForAFreeNameInTheCompanyFolder() async throws {
        try await withTemporaryFolder { root in
            let company = root.appending(path: "Acme", directoryHint: .isDirectory)
            let fileName = Transcript.fileName(sampleInfo, title: nil, timeZone: .gmt)
            _ = try save(in: root)

            let first = try save(in: company)
            let second = try save(in: company)

            #expect(first.lastPathComponent == fileName)
            #expect(second.lastPathComponent == "\(fileName.dropLast(4)) 2.txt")
            let names = try FileManager.default.contentsOfDirectory(atPath: company.path(percentEncoded: false))
            #expect(Set(names) == [first.lastPathComponent, second.lastPathComponent])
        }
    }

    @Test func saveNumbersTheSameTitle() async throws {
        try await withTemporaryFolder { folder in
            let title = String(repeating: "Họp đánh giá hiệu suất ", count: 20)
            let files = try (0..<2).map { _ in
                try TranscriptStore.save(segments, info: sampleInfo, title: title, in: folder, timeZone: .gmt)
            }

            let first = Transcript.fileName(sampleInfo, title: title, timeZone: .gmt)
            #expect(files[0].lastPathComponent == first)
            #expect(files[1].lastPathComponent == "\(first.dropLast(4)) 2.txt")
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

    @Test func saveKeepsATranscriptWithOnlyANote() async throws {
        try await withTemporaryFolder { folder in
            let note = Segment(speaker: .note, start: 0, end: 5, text: "Not recorded.")
            let file = try TranscriptStore.save([note], info: sampleInfo, title: nil, in: folder, timeZone: .gmt)

            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text == "Zoom, 2027-01-15 08:00\n\n[08:00:00] Note: Not recorded.\n")
        }
    }

    @Test func saveSaysThatNoSpeechWasFound() async throws {
        try await withTemporaryFolder { folder in
            let file = try TranscriptStore.save([], info: sampleInfo, title: nil, in: folder, timeZone: .gmt)

            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text == "Zoom, 2027-01-15 08:00\n\nNo speech was found.\n")
        }
    }
}
