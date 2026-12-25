import Foundation
import SQLite3
import Testing

@testable import MeetlogSearch

struct SearchSyncTests {
    private func damage(_ fixture: SearchFixture, _ change: (inout Data) -> Void) throws {
        var bytes = try fixture.indexBytes()
        change(&bytes)
        try bytes.write(to: fixture.indexURL)
    }

    private func openFileCount(at url: URL) -> Int {
        let name = url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
        return (0..<getdtablesize()).count { descriptor in
            var path = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(descriptor, F_GETPATH, &path) != -1 else { return false }
            return String(decoding: path.prefix { $0 != 0 }, as: UTF8.self).hasSuffix(name)
        }
    }

    private func permissions(of path: String) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    }

    @Test func findsNewFilesInTheFolderAndItsSubfolders() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "top.txt")
            try fixture.write("harbor", to: "Acme/first.txt")
            try fixture.write("harbor", to: "Acme/deeper/hidden.txt")
            try fixture.write("harbor", to: ".draft.txt")
            try fixture.write("harbor", to: ".Secret/file.txt")
            try fixture.write("harbor", to: "companies.json")
            try FileManager.default.createDirectory(at: fixture.url("Empty"), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: fixture.url("folder.txt"), withIntermediateDirectories: true)

            let sync = try await fixture.index.sync()

            #expect(sync.hasChanges)
            #expect(Set(sync.companies) == ["Acme", "Empty", "folder.txt"])
            let hits = try await fixture.index.hits(for: "harbor", company: nil)
            #expect(Set(hits.map(\.path)) == ["top.txt", "Acme/first.txt"])
            #expect(hits.first { $0.path == "top.txt" }?.company == nil)
            #expect(hits.first { $0.path == "Acme/first.txt" }?.company == "Acme")
        }
    }

    @Test func syncWithoutDifferencesHasNoChanges() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            try fixture.write(Data([0xFF, 0xFE, 0x41]), to: "unreadable.txt")

            #expect(try await fixture.index.sync().hasChanges)
            #expect(try await !fixture.index.sync().hasChanges)
            #expect(try await !SearchFixture.index(in: fixture.root).sync().hasChanges)
        }
    }

    @Test func missingFolderHasNoTranscripts() async throws {
        try await withSearchFixture { fixture in
            let sync = try await fixture.index.sync()

            #expect(sync.companies.isEmpty)
            #expect(try await fixture.paths(for: "").isEmpty)
            #expect(!FileManager.default.fileExists(atPath: fixture.transcriptsURL.path(percentEncoded: false)))
        }
    }

    @Test func folderMayBeALinkToAnotherFolder() async throws {
        try await withSearchFixture { fixture in
            let target = fixture.root.appending(path: "Elsewhere/Acme", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            try Data("harbor".utf8).write(to: target.appending(path: "a.txt", directoryHint: .notDirectory))
            try FileManager.default.createSymbolicLink(
                atPath: fixture.root.path(percentEncoded: false) + "/Transcripts",
                withDestinationPath: target.deletingLastPathComponent().path(percentEncoded: false))

            #expect(try await fixture.syncedPaths(for: "harbor") == ["Acme/a.txt"])
        }
    }

    @Test func linkToACompanyFolderIsACompany() async throws {
        try await withSearchFixture { fixture in
            let target = fixture.root.appending(path: "Elsewhere", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            try Data("harbor".utf8).write(to: target.appending(path: "a.txt", directoryHint: .notDirectory))
            try fixture.write("harbor", to: "top.txt")
            for (link, path) in [("Acme", "Elsewhere"), ("file.txt", "Elsewhere/a.txt"), ("Broken", "Gone")] {
                try FileManager.default.createSymbolicLink(
                    atPath: fixture.url(link).path(percentEncoded: false),
                    withDestinationPath: fixture.root.path(percentEncoded: false) + "/" + path)
            }

            #expect(try await fixture.index.sync().companies == ["Acme"])
            #expect(try await Set(fixture.paths(for: "harbor")) == ["top.txt", "Acme/a.txt"])
            #expect(try await fixture.paths(for: "harbor", company: "Acme") == ["Acme/a.txt"])
        }
    }

    @Test func unreadableCompanyFolderIsNotListed() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "Acme/a.txt")
            try fixture.write("harbor", to: "Example/b.txt")
            let path = fixture.url("Acme").path(percentEncoded: false)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path) }

            #expect(try await fixture.index.sync().companies == ["Example"])
            #expect(try await fixture.paths(for: "harbor") == ["Example/b.txt"])
        }
    }

    @Test func fileThatChangesDuringTheSyncIsLeftForTheNextOne() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("the harb", to: "a.txt")
            let listed = TranscriptFile(path: "a.txt", company: nil, size: 10, modification: sampleDate(day: 0))

            try await fixture.index.sync(to: [listed])
            #expect(try await fixture.paths(for: "").isEmpty)

            try fixture.write("the harbor", to: "a.txt")
            #expect(try await fixture.syncedPaths(for: "harbor") == ["a.txt"])
        }
    }

    @Test func renamedCompanyFolderMovesItsTranscripts() async throws {
        try await withSearchFixture { fixture in
            for number in 0..<3 {
                try fixture.write("harbor", to: "Acme/\(number).txt", day: number)
            }
            _ = try await fixture.index.sync()

            try FileManager.default.moveItem(at: fixture.url("Acme"), to: fixture.url("Example"))

            #expect(
                try await fixture.syncedPaths(for: "harbor") == ["Example/2.txt", "Example/1.txt", "Example/0.txt"])
            #expect(try fixture.indexBytes().range(of: Data("Acme".utf8)) == nil)
        }
    }

    @Test func changedFileIsReplaced() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            #expect(try await fixture.syncedPaths(for: "harbor") == ["a.txt"])

            try fixture.write("garden", to: "a.txt", day: 1)

            #expect(try await fixture.syncedPaths(for: "harbor").isEmpty)
            #expect(try await fixture.paths(for: "garden") == ["a.txt"])
            #expect(try await fixture.paths(for: "") == ["a.txt"])
        }
    }

    @Test func movedFileChangesItsCompany() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "Acme/a.txt")
            try fixture.write("other", to: "Example/b.txt")
            _ = try await fixture.index.sync()

            try FileManager.default.moveItem(at: fixture.url("Acme/a.txt"), to: fixture.url("Example/a.txt"))

            #expect(try await fixture.syncedPaths(for: "harbor") == ["Example/a.txt"])
            #expect(try await fixture.paths(for: "harbor", company: "Acme").isEmpty)
            #expect(try await fixture.paths(for: "harbor", company: "Example") == ["Example/a.txt"])
        }
    }

    @Test func unreadableFileDoesNotStopTheOthers() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            try fixture.write(Data([0x68, 0xFF, 0xFE]), to: "b.txt")
            try fixture.write("harbor", to: "c.txt")
            try fixture.write("harbor", to: "locked.txt")
            try FileManager.default.setAttributes(
                [.posixPermissions: 0], ofItemAtPath: fixture.url("locked.txt").path(percentEncoded: false))

            #expect(try await Set(fixture.syncedPaths(for: "")) == ["a.txt", "c.txt"])

            try fixture.write(Data([0xFF]), to: "a.txt", day: 1)
            #expect(try await fixture.syncedPaths(for: "") == ["c.txt"])
        }
    }

    @Test func deletedTranscriptLeavesNoTextInTheIndex() async throws {
        try await withSearchFixture { fixture in
            let words = (0..<400).map { "zq\(String($0 * 7919, radix: 36))xv" }
            for number in 0..<60 {
                let filler = (0..<3000).map { "word\(($0 * 31 + number * 17) % 2500)" }.joined(separator: " ")
                try fixture.write(filler, to: "Acme/keep \(number).txt")
            }
            let secret = "[10:00:00] Quillon Vextrup: \(words.joined(separator: " "))"
            try fixture.write(secret, to: "Acme/Zebrafinch.txt")
            _ = try await fixture.index.sync()
            let isStored = try fixture.indexBytes().range(of: Data(words[7].utf8)) != nil
            #expect(isStored)

            try FileManager.default.removeItem(at: fixture.url("Acme/Zebrafinch.txt"))
            #expect(try await fixture.syncedPaths(for: words[7]).isEmpty)

            let bytes = try fixture.indexBytes()
            let left = (words + ["Quillon", "quillon", "Vextrup", "vextrup", "Zebrafinch", "zebrafinch"])
                .filter { bytes.range(of: Data($0.utf8)) != nil }
            #expect(left.isEmpty)
            #expect(try await fixture.paths(for: "").count == 60)
        }
    }

    @Test func indexIsPrivate() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            _ = try await fixture.index.sync()
            let path = fixture.indexURL.path(percentEncoded: false)
            #expect(try permissions(of: path) == 0o600)

            let database = try Database(file: fixture.indexURL)
            try database.transaction {
                try database.execute("DELETE FROM transcript")
                #expect(try permissions(of: path + "-journal") == 0o600)
            }
        }
    }

    @Test func damagedFileIsBuiltAgain() async throws {
        try await withSearchFixture { fixture in
            for number in 0..<30 {
                try fixture.write("harbor " + String(repeating: "stone ", count: 2000), to: "\(number).txt")
            }
            _ = try await fixture.index.sync()

            let damages: [(inout Data) -> Void] = [
                { $0 = Data("this is not a database, only some text".utf8) },
                { $0.replaceSubrange(4096..<$0.count, with: Data(repeating: 0xA5, count: $0.count - 4096)) },
                { $0 = $0.prefix($0.count / 3) },
            ]
            for damageFile in damages {
                try damage(fixture, damageFile)
                let reopened = SearchFixture.index(in: fixture.root)

                _ = try await reopened.sync()

                #expect(try await reopened.hits(for: "harbor", company: nil).count == 30)
            }
        }
    }

    @Test func anotherLayoutVersionIsBuiltAgain() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            for version in [0, 99] {
                try? FileManager.default.removeItem(at: fixture.indexURL)
                try Database(file: fixture.indexURL).execute(
                    "CREATE TABLE transcript(old TEXT); PRAGMA user_version = \(version)")
                let index = SearchFixture.index(in: fixture.root)

                _ = try await index.sync()

                #expect(try await index.hits(for: "harbor", company: nil).map(\.path) == ["a.txt"])
            }
        }
    }

    @Test func errorKeepsTheCodeOfSQLite() async throws {
        try await withSearchFixture { fixture in
            let database = try Database(file: fixture.indexURL)

            let error = #expect(throws: DatabaseError.self) { try database.execute("SELECT * FROM missing") }

            #expect((error as? NSError)?.code == Int(SQLITE_ERROR))
        }
    }

    @Test func missingTablesAreBuiltAgain() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            _ = try await fixture.index.sync()
            try Database(file: fixture.indexURL).execute("DROP TABLE entry")

            #expect(try await fixture.paths(for: "harbor") == ["a.txt"])
        }
    }

    @Test func indexDeletedWhileItIsOpenDoesNotStopTheSearch() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            _ = try await fixture.index.sync()

            try FileManager.default.removeItem(at: fixture.indexURL)
            try fixture.write("harbor", to: "b.txt")

            #expect(try await Set(fixture.syncedPaths(for: "harbor")) == ["a.txt", "b.txt"])
        }
    }

    @Test func indexBuiltAgainWhileItIsOpenIsAChange() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            _ = try await fixture.index.sync()

            try FileManager.default.removeItem(at: fixture.indexURL)
            try fixture.write("harbor", to: "b.txt")
            #expect(try await fixture.index.sync().hasChanges)
            #expect(try await !fixture.index.sync().hasChanges)

            try Database(file: fixture.indexURL).execute("DROP TABLE entry")
            #expect(try await fixture.paths(for: "harbor").count == 2)
            #expect(try await fixture.index.sync().hasChanges)
            #expect(try await !fixture.index.sync().hasChanges)
        }
    }

    @Test func closedIndexOpensAgainByItself() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            _ = try await fixture.index.sync()
            #expect(openFileCount(at: fixture.indexURL) == 1)

            await fixture.index.close()
            #expect(openFileCount(at: fixture.indexURL) == 0)

            #expect(try await fixture.paths(for: "harbor") == ["a.txt"])
            #expect(try await !fixture.index.sync().hasChanges)
        }
    }

    @Test func cancelledSyncDoesNotOpenAClosedIndex() async throws {
        try await withSearchFixture { fixture in
            _ = try await fixture.index.sync()
            await fixture.index.close()

            let sync = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await fixture.index.sync()
            }

            await #expect(throws: CancellationError.self) { try await sync.value }
            #expect(openFileCount(at: fixture.indexURL) == 0)
        }
    }

    @Test func fullDiskKeepsTheIndex() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            _ = try await fixture.index.sync()
            try await fixture.index.execute("PRAGMA max_page_count = 1")
            try fixture.write((0..<20_000).map { "word\($0)" }.joined(separator: " "), to: "b.txt")

            let error = await #expect(throws: DatabaseError.self) { try await fixture.index.sync() }

            #expect(error?.code == SQLITE_FULL)
            #expect(try await fixture.paths(for: "harbor") == ["a.txt"])
        }
    }

    @Test func lockedIndexIsKept() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            _ = try await fixture.index.sync()
            try await fixture.index.execute("PRAGMA busy_timeout = 0")
            let other = try Database(file: fixture.indexURL)
            try other.execute("BEGIN IMMEDIATE")
            try fixture.write("harbor", to: "b.txt")

            let error = await #expect(throws: DatabaseError.self) { try await fixture.index.sync() }

            #expect(error?.code == SQLITE_BUSY)
            #expect(try await fixture.paths(for: "harbor") == ["a.txt"])
            try other.execute("ROLLBACK")
            #expect(try await fixture.syncedPaths(for: "harbor").count == 2)
        }
    }

    @Test func throwsWhenTheIndexCannotBeBuiltAgain() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            let path = fixture.root.path(percentEncoded: false)
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path) }

            await #expect(throws: (any Error).self) { try await fixture.index.sync() }
        }
    }

    @Test func cancelledSyncKeepsTheIndexAsItWas() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("harbor", to: "a.txt")
            _ = try await fixture.index.sync()
            try fixture.write("harbor", to: "b.txt")

            let sync = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await fixture.index.sync()
            }

            await #expect(throws: CancellationError.self) { try await sync.value }
            #expect(try await fixture.paths(for: "harbor") == ["a.txt"])
            #expect(try await Set(fixture.syncedPaths(for: "harbor")) == ["a.txt", "b.txt"])
        }
    }
}
