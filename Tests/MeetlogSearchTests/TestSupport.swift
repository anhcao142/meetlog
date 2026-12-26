import Foundation
import Testing

@testable import MeetlogSearch

struct SearchFixture {
    let root: URL
    let index: SearchIndex

    var transcriptsURL: URL { root.appending(path: "Transcripts", directoryHint: .isDirectory) }
    var indexURL: URL { root.appending(path: "search.sqlite", directoryHint: .notDirectory) }

    init(root: URL) {
        self.root = root
        index = Self.index(in: root)
    }

    static func index(in root: URL) -> SearchIndex {
        SearchIndex(
            file: root.appending(path: "search.sqlite", directoryHint: .notDirectory),
            transcriptsURL: root.appending(path: "Transcripts", directoryHint: .isDirectory),
            timeZone: .gmt)
    }

    func url(_ path: String) -> URL {
        transcriptsURL.appending(path: path, directoryHint: .notDirectory)
    }

    func write(_ text: String, to path: String, day: Int = 0) throws {
        try write(Data(text.utf8), to: path, day: day)
    }

    func write(_ contents: Data, to path: String, day: Int = 0) throws {
        let file = url(path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: file)
        try FileManager.default.setAttributes(
            [.modificationDate: sampleDate(day: day)], ofItemAtPath: file.path(percentEncoded: false))
    }

    func paths(for text: String, company: String? = nil) async throws -> [String] {
        try await index.hits(for: text, company: company).map(\.path)
    }

    func expect(
        _ text: String, company: String? = nil, finds paths: Set<String>,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let found = try await self.paths(for: text, company: company)
        #expect(Set(found) == paths, "\(text)", sourceLocation: sourceLocation)
    }

    func syncedPaths(for text: String) async throws -> [String] {
        _ = try await index.sync()
        return try await paths(for: text)
    }

    func indexBytes() throws -> Data {
        try Data(contentsOf: indexURL)
    }
}

extension SearchIndex {
    func execute(_ sql: String) throws {
        try database().execute(sql)
    }

    func sync(to files: [TranscriptFile]) throws {
        try update(database(), to: files)
    }
}

func sampleDate(day: Int) -> Date {
    Date(timeIntervalSince1970: 1_800_000_000 + Double(day) * 86_400)
}

func withSearchFixture<Value>(_ body: (SearchFixture) async throws -> Value) async throws -> Value {
    let root = FileManager.default.temporaryDirectory
        .appending(path: "meetlog-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    return try await body(SearchFixture(root: root))
}

func marked(_ text: MarkedText?) -> [String] {
    guard let text else { return [] }
    return text.marks.map { (text.text as NSString).substring(with: $0) }
}
