import Foundation
import MeetlogCore
import MeetlogSpeech
import Testing

struct RecordingFolderTests {
    @Test func createWritesInfoReadableOnlyByTheUser() async throws {
        try await withTemporaryFolder { root in
            let folder = try RecordingFolder.create(in: root.appending(path: "new"), info: sampleInfo)

            let info = try folder.info()
            #expect(info.appName == sampleInfo.appName)
            #expect(info.start == sampleInfo.start)
            #expect(try permissions(of: folder.url) == 0o700)
            #expect(try permissions(of: folder.url.appending(path: "info.json")) == 0o600)
            #expect(folder.meFile.lastPathComponent == "me.pcm")
            #expect(folder.othersFile.lastPathComponent == "others.pcm")
        }
    }

    @Test func unfinishedListsFoldersOldestFirst() async throws {
        try await withTemporaryFolder { root in
            var created: [RecordingFolder] = []
            for _ in 0..<5 {
                created.append(try RecordingFolder.create(in: root, info: sampleInfo))
            }
            try Data().write(to: root.appending(path: "stray.txt"))

            #expect(try RecordingFolder.unfinished(in: root) == created)
        }
    }

    @Test func unfinishedIsEmptyWhenTheRootIsMissing() async throws {
        try await withTemporaryFolder { root in
            let folders = try RecordingFolder.unfinished(in: root.appending(path: "missing"))

            #expect(folders.isEmpty)
        }
    }

    @Test func brokenInfoThrowsAndTheFolderIsStillListed() async throws {
        try await withTemporaryFolder { root in
            let folder = try RecordingFolder.create(in: root, info: sampleInfo)
            try Data("{\"appName\":".utf8).write(to: folder.url.appending(path: "info.json"))

            #expect(throws: DecodingError.self) { try folder.info() }
            #expect(try RecordingFolder.unfinished(in: root) == [folder])
        }
    }

    @Test func deleteRemovesTheFolder() async throws {
        try await withTemporaryFolder { root in
            let folder = try RecordingFolder.create(in: root, info: sampleInfo)
            try Data([1, 2]).write(to: folder.meFile)

            try folder.delete()

            #expect(try RecordingFolder.unfinished(in: root).isEmpty)
            #expect(throws: CocoaError.self) { try folder.delete() }
        }
    }

    @Test func interruptedDeleteRemovesTheAudioAndTheSpeakersBeforeTheInfo() async throws {
        try await withTemporaryFolder { root in
            let folder = try RecordingFolder.create(in: root, info: sampleInfo)
            try Data([1, 2]).write(to: folder.meFile)
            try Data([1, 2]).write(to: folder.othersFile)
            var speakerFile = SpeakerFile(folder: folder)
            try speakerFile.add(SpeakerReading(time: 1, people: nil, meetCode: nil))
            let infoPath = folder.url.appending(path: "info.json").path(percentEncoded: false)
            try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: infoPath)
            defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: infoPath) }

            #expect(throws: CocoaError.self) { try folder.delete() }

            let path = folder.url.path(percentEncoded: false)
            #expect(try FileManager.default.contentsOfDirectory(atPath: path) == ["info.json"])
            #expect(try folder.info() == sampleInfo)
        }
    }

    @Test func createFolderIsPrivate() async throws {
        try await withTemporaryFolder { root in
            let folder = root.appending(path: "Meetlog", directoryHint: .isDirectory)

            try PrivateFile.createFolder(at: folder)
            try PrivateFile.createFolder(at: folder)

            #expect(try permissions(of: folder) == 0o700)
        }
    }
}
