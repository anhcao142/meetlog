import Foundation

public struct SearchSync: Sendable {
    public let companies: [String]
    public let hasChanges: Bool
}

public actor SearchIndex {
    private static let layoutVersion: Int64 = 1
    private static let layout = """
        CREATE TABLE transcript(
            id INTEGER PRIMARY KEY,
            path TEXT NOT NULL UNIQUE,
            company TEXT,
            date REAL NOT NULL,
            title TEXT NOT NULL,
            size INTEGER NOT NULL,
            modification REAL NOT NULL
        );
        CREATE VIRTUAL TABLE entry USING fts5(
            title, names, text, tokenize = 'porter unicode61 remove_diacritics 2', prefix = 1
        );
        INSERT INTO entry(entry, rank) VALUES('secure-delete', 1);
        PRAGMA user_version = \(layoutVersion);
        """
    private static let hitColumns =
        "transcript.path, transcript.title, transcript.date, transcript.company"
    private static let entryAtPath = "rowid = (SELECT id FROM transcript WHERE path = ?)"
    // Taking one transcript out of the index takes as long as adding about 25.
    private static let rebuildShare = 25
    private static let snippetWordCount = 12
    private static let startLength: Int64 = 200

    private let file: URL
    private let transcriptsURL: URL
    private let timeZone: TimeZone
    private var openedDatabase: Database?
    private var hasUnreportedChanges = false

    public init(file: URL, transcriptsURL: URL, timeZone: TimeZone) {
        self.file = file
        self.transcriptsURL = transcriptsURL
        self.timeZone = timeZone
    }

    public func sync() throws -> SearchSync {
        try Task.checkCancellation()
        let folder = try TranscriptFolder(url: transcriptsURL)
        do {
            try update(try database(), to: folder.files)
        } catch let error as DatabaseError where error.isCuredByRebuild {
            try rebuild(from: folder.files)
        }
        let hasChanges = hasUnreportedChanges
        hasUnreportedChanges = false
        return SearchSync(companies: folder.companies, hasChanges: hasChanges)
    }

    public func close() {
        openedDatabase = nil
    }

    public func hits(for text: String, company: String?) throws -> [SearchHit] {
        try Task.checkCancellation()
        let query = SearchQuery(text)
        return try repairing { database in
            if query.expressions.isEmpty { return try newestHits(in: company, from: database) }
            var hits: [SearchHit] = []
            for expression in query.expressions where hits.count < ScoredHit.countLimit {
                let foundPaths = Set(hits.map(\.path))
                hits += try rankedHits(for: expression, in: company, from: database)
                    .filter { !foundPaths.contains($0.path) }
            }
            if hits.isEmpty, let looseExpression = query.looseExpression {
                return try rankedHits(for: looseExpression, in: company, from: database)
            }
            return Array(hits.prefix(ScoredHit.countLimit))
        }
    }

    public func snippet(of hit: SearchHit) throws -> MarkedText? {
        try Task.checkCancellation()
        let snippet = try repairing { database in
            guard let expression = hit.expression else {
                return try database.rows(
                    "SELECT substr(text, 1, ?) FROM entry WHERE \(Self.entryAtPath)",
                    [.integer(Self.startLength), .text(hit.path)]
                ) { $0.text(0) ?? "" }.first
            }
            return try database.rows(
                "SELECT snippet(entry, 2, ?, ?, '…', ?) FROM entry WHERE entry MATCH ? AND \(Self.entryAtPath)",
                [
                    .text(MarkedText.start), .text(MarkedText.end), .integer(Int64(Self.snippetWordCount)),
                    .text(expression), .text(hit.path),
                ]
            ) { $0.text(0) ?? "" }.first
        }
        return snippet.map { MarkedText(marked: $0.replacing("\n", with: " ")) }
    }

    public func transcript(of hit: SearchHit) throws -> MarkedText? {
        try Task.checkCancellation()
        let url = transcriptsURL.appending(path: hit.path, directoryHint: .notDirectory)
        guard let contents = Self.contents(of: url) else { return nil }
        guard let expression = hit.expression else { return MarkedText(text: contents, marks: []) }

        let marked = try repairing { database in
            try database.rows(
                "SELECT highlight(entry, 2, ?, ?) FROM entry WHERE entry MATCH ? AND \(Self.entryAtPath)",
                [.text(MarkedText.start), .text(MarkedText.end), .text(expression), .text(hit.path)]
            ) { $0.text(0) ?? "" }.first
        }
        let document = document(contents, at: hit.path, modification: hit.date)
        let spoken = marked.map(MarkedText.init(marked:))
        guard let spoken, spoken.text == document.spokenText else { return MarkedText(text: contents, marks: []) }
        return MarkedText(text: contents, marks: spoken.marks.map(document.range(ofSpoken:)))
    }

    private func newestHits(in company: String?, from database: Database) throws -> [SearchHit] {
        try database.rows(
            """
            SELECT \(Self.hitColumns) FROM transcript
            WHERE ?1 IS NULL OR company = ?1 ORDER BY date DESC LIMIT ?2
            """,
            [Self.value(company), .integer(Int64(ScoredHit.countLimit))]
        ) { Self.hit(from: $0, expression: nil) }
    }

    private func rankedHits(
        for expression: String, in company: String?, from database: Database
    ) throws -> [SearchHit] {
        let scoredHits = try database.rows(
            """
            SELECT \(Self.hitColumns), -bm25(entry, 10, 5, 1) FROM entry
            JOIN transcript ON transcript.id = entry.rowid
            WHERE entry MATCH ?1 AND (?2 IS NULL OR company = ?2)
            """,
            [.text(expression), Self.value(company)]
        ) { ScoredHit(hit: Self.hit(from: $0, expression: expression), score: $0.real(4)) }
        return ScoredHit.ranked(scoredHits)
    }

    private static func hit(from row: DatabaseRow, expression: String?) -> SearchHit {
        SearchHit(
            path: row.text(0) ?? "",
            title: row.text(1) ?? "",
            date: Date(timeIntervalSinceReferenceDate: row.real(2)),
            company: row.text(3),
            expression: expression)
    }

    private static func value(_ text: String?) -> DatabaseValue {
        text.map(DatabaseValue.text) ?? .null
    }
}

extension SearchIndex {
    private func repairing<Value>(_ body: (Database) throws -> Value) throws -> Value {
        do {
            return try body(try database())
        } catch let error as DatabaseError where error.isCuredByRebuild {
            try rebuild(from: try TranscriptFolder(url: transcriptsURL).files)
            return try body(try database())
        }
    }

    private func rebuild(from files: [TranscriptFile]) throws {
        try update(try newDatabase(), to: files)
    }

    func database() throws -> Database {
        if let openedDatabase { return openedDatabase }
        let database = try Database(file: file)
        let version = try database.rows("PRAGMA user_version") { $0.integer(0) }.first
        guard version == Self.layoutVersion else { return try newDatabase() }
        openedDatabase = database
        return database
    }

    private func newDatabase() throws -> Database {
        openedDatabase = nil
        for suffix in ["", "-journal", "-wal", "-shm"] {
            do {
                try FileManager.default.removeItem(atPath: file.path(percentEncoded: false) + suffix)
            } catch CocoaError.fileNoSuchFile {
                continue
            }
        }
        let database = try Database(file: file)
        try database.transaction { try database.execute(Self.layout) }
        openedDatabase = database
        hasUnreportedChanges = true
        return database
    }

    func update(_ database: Database, to files: [TranscriptFile]) throws {
        let entries = try database.rows("SELECT path, company, size, modification, id FROM transcript") { row in
            let file = TranscriptFile(
                path: row.text(0) ?? "",
                company: row.text(1),
                size: row.integer(2),
                modification: Date(timeIntervalSinceReferenceDate: row.real(3)))
            return (file: file, id: row.integer(4))
        }
        let filesByPath = Dictionary(files.map { ($0.path, $0) }) { first, _ in first }
        let staleEntries = entries.filter { filesByPath[$0.file.path] != $0.file }
        let currentPaths = Set(entries.map(\.file.path)).subtracting(staleEntries.map(\.file.path))
        let newFiles = files.filter { !currentPaths.contains($0.path) }
        if staleEntries.isEmpty, newFiles.isEmpty { return }
        if staleEntries.count * Self.rebuildShare > entries.count {
            return try rebuild(from: files)
        }

        var addedCount = 0
        try database.transaction {
            for entry in staleEntries {
                try Task.checkCancellation()
                try database.run("DELETE FROM entry WHERE rowid = ?", [.integer(entry.id)])
                try database.run("DELETE FROM transcript WHERE id = ?", [.integer(entry.id)])
            }
            for file in newFiles {
                try Task.checkCancellation()
                let isAdded = try autoreleasepool { try add(file, to: database) }
                addedCount += isAdded ? 1 : 0
            }
        }
        if !staleEntries.isEmpty || addedCount > 0 {
            hasUnreportedChanges = true
        }
    }

    private func add(_ file: TranscriptFile, to database: Database) throws -> Bool {
        let url = transcriptsURL.appending(path: file.path, directoryHint: .notDirectory)
        guard let contents = Self.contents(of: url), contents.utf8.count == file.size else { return false }
        let document = document(contents, at: file.path, modification: file.modification)
        try database.run(
            "INSERT INTO transcript(path, company, date, title, size, modification) VALUES(?, ?, ?, ?, ?, ?)",
            [
                .text(file.path), Self.value(file.company), .real(document.date.timeIntervalSinceReferenceDate),
                .text(document.title), .integer(file.size), .real(file.modification.timeIntervalSinceReferenceDate),
            ])
        try database.run(
            "INSERT INTO entry(rowid, title, names, text) VALUES(last_insert_rowid(), ?, ?, ?)",
            [
                .text(document.title.withoutMarks), .text(document.speakerNames.joined(separator: "\n").withoutMarks),
                .text(document.spokenText),
            ])
        return true
    }

    private static func contents(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(validating: data, as: UTF8.self)
    }

    private func document(_ contents: String, at path: String, modification: Date) -> TranscriptDocument {
        let fileName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        return TranscriptDocument(
            contents: contents, fileName: fileName, modification: modification, timeZone: timeZone)
    }
}
