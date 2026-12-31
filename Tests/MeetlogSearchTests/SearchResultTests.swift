import Foundation
import Testing

@testable import MeetlogSearch

struct SearchResultTests {
    private func text(_ said: String, times count: Int, of lineCount: Int = 200) -> String {
        (0..<lineCount).map { line in
            let step = lineCount / max(count, 1)
            let isSaid = count > 0 && line.isMultiple(of: step) && line / step < count
            return isSaid ? "[10:00:00] Me: so \(said) then" : "[10:00:00] Me: filler line about nothing"
        }.joined(separator: "\n")
    }

    private func syncedPaths(_ fixture: SearchFixture, for text: String) async throws -> [String] {
        for number in 0..<20 {
            try fixture.write(self.text("", times: 0), to: "other \(number).txt", day: 50)
        }
        return try await fixture.syncedPaths(for: text)
    }

    @Test(arguments: zip([1, 0.76, 0.74, 0.56, 0.54, 0.31, 0.29, 0], [0, 0, 1, 1, 2, 2, 3, 3]))
    func bandComparesAScoreWithTheBest(share: Double, band: Int) {
        #expect(ScoredHit.band(of: share * 8, best: 8) == band)
    }

    @Test func aboutEquallyRelevantTranscriptsAreSortedByDate() async throws {
        try await withSearchFixture { fixture in
            for (day, count) in [12, 14, 11, 13].enumerated() {
                try fixture.write(text("harbor", times: count), to: "\(day).txt", day: day)
            }

            #expect(try await syncedPaths(fixture, for: "harbor") == ["3.txt", "2.txt", "1.txt", "0.txt"])
        }
    }

    @Test func aTopicComesBeforeANewerMention() async throws {
        try await withSearchFixture { fixture in
            try fixture.write(text("harbor", times: 15), to: "topic.txt", day: 0)
            try fixture.write(text("harbor", times: 1), to: "mention.txt", day: 9)

            #expect(try await syncedPaths(fixture, for: "harbor") == ["topic.txt", "mention.txt"])
        }
    }

    @Test func titleCountsMoreThanNamesAndNamesMoreThanText() async throws {
        try await withSearchFixture { fixture in
            try fixture.write(text("", times: 0), to: "Harbor.txt", day: 0)
            try fixture.write(text("", times: 0) + "\n[10:00:00] Harbor Lind: yes", to: "name.txt", day: 1)
            try fixture.write(text("harbor", times: 1), to: "text.txt", day: 2)
            _ = try await syncedPaths(fixture, for: "harbor")

            let database = try Database(file: fixture.indexURL)
            let paths = try database.rows(
                """
                SELECT path FROM entry JOIN transcript ON id = entry.rowid
                WHERE entry MATCH 'harbor' ORDER BY bm25(entry, 10, 5, 1)
                """
            ) { $0.text(0) }

            #expect(paths == ["Harbor.txt", "name.txt", "text.txt"])
            #expect(try await fixture.paths(for: "harbor").last == "text.txt")
        }
    }

    @Test func wordsNextToEachOtherRankHigher() async throws {
        try await withSearchFixture { fixture in
            try fixture.write(text("harbor garden", times: 4), to: "together.txt", day: 0)
            try fixture.write(text("garden or harbor", times: 4), to: "apart.txt", day: 9)

            #expect(try await syncedPaths(fixture, for: "harbor garden") == ["together.txt", "apart.txt"])
        }
    }

    @Test func listsAtMostTwoHundredTranscripts() async throws {
        try await withSearchFixture { fixture in
            for day in 0..<230 {
                try fixture.write("harbor", to: "\(day).txt", day: day)
            }

            let newest = (30..<230).reversed().map { "\($0).txt" }
            #expect(try await fixture.syncedPaths(for: "harbor") == newest)
            #expect(try await fixture.paths(for: "") == newest)
        }
    }

    @Test func snippetShowsTheFoundWordsOrTheStart() async throws {
        try await withSearchFixture { fixture in
            try fixture.write(text("harbor", times: 1) + "\nwe deployed 🎉 the garden", to: "a.txt")
            _ = try await fixture.index.sync()

            for (search, words) in [("deploy", ["deployed"]), ("harbor", ["harbor"]), ("\"garden\"", ["garden"])] {
                let hit = try #require(try await fixture.index.hits(for: search, company: nil).first)
                let snippet = try await fixture.index.snippet(of: hit)
                #expect(marked(snippet) == words)
                #expect(snippet?.text.contains("\n") == false)
            }
            let hit = try #require(try await fixture.index.hits(for: "", company: nil).first)
            let start = try await fixture.index.snippet(of: hit)
            #expect(start?.text.hasPrefix("so harbor then filler line") == true)
            #expect(start?.marks.isEmpty == true)
        }
    }

    @Test func transcriptShowsTheTimesAndMarksTheFoundWords() async throws {
        try await withSearchFixture { fixture in
            let contents = "[10:00:00] Me: We deployed 🎉.\n[10:00:05] Nora: Deploy the garden.\n"
            try fixture.write(contents, to: "a.txt")
            _ = try await fixture.index.sync()

            let hit = try #require(try await fixture.index.hits(for: "nora garden deploy", company: nil).first)
            let transcript = try await fixture.index.transcript(of: hit)

            #expect(transcript?.text == contents)
            #expect(marked(transcript) == ["deployed", "Nora", "Deploy", "garden"])
        }
    }

    @Test func fileChangedSinceTheSyncIsShownWithoutMarks() async throws {
        try await withSearchFixture { fixture in
            try fixture.write("the harbor", to: "a.txt")
            _ = try await fixture.index.sync()
            let hit = try #require(try await fixture.index.hits(for: "harbor", company: nil).first)

            try fixture.write("now the harbor", to: "a.txt")
            let transcript = try await fixture.index.transcript(of: hit)
            #expect(transcript?.text == "now the harbor")
            #expect(transcript?.marks.isEmpty == true)

            try FileManager.default.removeItem(at: fixture.url("a.txt"))
            #expect(try await fixture.index.transcript(of: hit) == nil)
        }
    }
}
