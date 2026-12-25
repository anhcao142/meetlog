import Foundation
import MeetlogCore
import MeetlogSpeech
import Testing

struct CompanyFileTests {
    private func write(_ json: String, in folder: URL) throws {
        try Data(json.utf8).write(to: folder.appending(path: "companies.json", directoryHint: .notDirectory))
    }

    @Test func readsTheLatestCompanies() async throws {
        try await withTemporaryFolder { folder in
            for name in ["Acme", "Example"] {
                try write(#"{ "companies": [{ "folder": "\#(name)", "apps": ["Zoom"] }] }"#, in: folder)

                let companies = try CompanyFile.companies(in: folder)

                #expect(companies?.folderName(for: sampleInfo, event: nil) == name)
            }
        }
    }

    @Test func missingFileHasNoCompaniesAndIsNotCreated() async throws {
        try await withTemporaryFolder { root in
            let folder = root.appending(path: "Transcripts", directoryHint: .isDirectory)

            for missing in [root, folder] {
                let companies = try CompanyFile.companies(in: missing)
                #expect(companies == nil)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false)).isEmpty)
        }
    }

    @Test func brokenFileThrows() async throws {
        try await withTemporaryFolder { folder in
            try write(#"{ "companies": [{ "folder": "Acme" "#, in: folder)

            #expect(throws: DecodingError.self) { try CompanyFile.companies(in: folder) }
        }
    }

    @Test func unreadableFileThrows() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "companies.json", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)

            #expect(throws: CocoaError.self) { try CompanyFile.companies(in: folder) }
        }
    }
}
