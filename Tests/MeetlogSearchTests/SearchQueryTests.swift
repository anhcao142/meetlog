import Testing

@testable import MeetlogSearch

struct SearchQueryTests {
    private func withTranscripts(
        _ texts: [String: String], _ body: (SearchFixture) async throws -> Void
    ) async throws {
        try await withSearchFixture { fixture in
            for (path, text) in texts {
                try fixture.write(text, to: path)
            }
            _ = try await fixture.index.sync()
            try await body(fixture)
        }
    }

    @Test func findsOtherFormsOfAWordAndIgnoresAccentsAndCase() async throws {
        try await withTranscripts(["a.txt": "We deployed the café menu.", "b.txt": "Nothing here."]) { fixture in
            for text in ["deploy", "DEPLOYING", "deploys ", "cafe", "Cafe\u{301}", "menu"] {
                try await fixture.expect(text, finds: ["a.txt"])
            }
        }
    }

    @Test func allWordsMustMatch() async throws {
        let texts = ["a.txt": "the harbor and the garden", "b.txt": "the harbor", "c.txt": "the garden"]
        try await withTranscripts(texts) { fixture in
            try await fixture.expect("garden harbor", finds: ["a.txt"])
        }
    }

    @Test func wordsMayBeInTheTitleTheNamesAndTheText() async throws {
        try await withTranscripts(["Garden.txt": "[10:00:00] Nora Lind: the harbor"]) { fixture in
            try await fixture.expect("garden nora harbor", finds: ["Garden.txt"])
        }
    }

    @Test func someOfTheWordsMatchWhenNoTranscriptHasAll() async throws {
        let texts = ["a.txt": "the harbor", "b.txt": "the garden", "c.txt": "the lake"]
        try await withTranscripts(texts) { fixture in
            try await fixture.expect("harbor garden mountain", finds: ["a.txt", "b.txt"])
        }
    }

    @Test func quotedWordsMustStandTogether() async throws {
        let texts = ["a.txt": "the budget review is late", "b.txt": "review the budget", "c.txt": "a budget"]
        try await withTranscripts(texts) { fixture in
            for text in ["\"budget review\"", "“budget review”", "\"budget rev", "late \"budget review\""] {
                try await fixture.expect(text, finds: ["a.txt"])
            }
            try await fixture.expect("\"budget rev\"", finds: [])
        }
    }

    @Test func onlyTheLastWordMatchesAsABeginningWhileItIsTyped() async throws {
        try await withTranscripts(["a.txt": "the harbor and the garden"]) { fixture in
            try await fixture.expect("harbor gard", finds: ["a.txt"])
            try await fixture.expect("gard", finds: ["a.txt"])
            try await fixture.expect("gard ", finds: [])
            try await fixture.expect("\"gard\"", finds: [])
        }
    }

    @Test(arguments: [
        "meeting", "deployment", "organization", "running", "planned", "responsibility", "operational", "payment",
    ])
    func everyBeginningOfAWordFindsIt(word: String) async throws {
        try await withTranscripts(["a.txt": "the \(word) today", "b.txt": "nothing"]) { fixture in
            for length in 3...word.count {
                let text = String(word.prefix(length))
                try await fixture.expect(text, finds: ["a.txt"])
                try await fixture.expect("the \(text)", finds: ["a.txt"])
            }
        }
    }

    @Test(arguments: [("runn", "runner", "running"), ("plann", "planner", "planning"), ("taxi", "taxi", "tax")])
    func wordsThatStartAsTypedComeBeforeOtherForms(text: String, typed: String, other: String) async throws {
        try await withSearchFixture { fixture in
            try fixture.write("the \(typed) today", to: "typed.txt", day: 0)
            try fixture.write("the \(other) today", to: "other.txt", day: 1)
            _ = try await fixture.index.sync()

            #expect(try await fixture.paths(for: text) == ["typed.txt", "other.txt"])
            #expect(try await fixture.paths(for: "the \(text)") == ["typed.txt", "other.txt"])
        }
    }

    @Test func wordWithAnEndingDoesNotFindOtherWordsWithTheSameStart() async throws {
        let texts = ["a.txt": "we planned it", "b.txt": "a plant and a planet"]
        try await withTranscripts(texts) { fixture in
            try await fixture.expect("planning", finds: ["a.txt"])
            try await fixture.expect("plan", finds: ["a.txt", "b.txt"])
        }
    }

    @Test(arguments: [
        "\"", "\"\"", "\"\"\"", "*", "AND", "OR", "NOT", "NEAR(", "harbor AND", "-harbor", "harbor -", "title:harbor",
        "^harbor", "harbor*", "(harbor", "harbor)", "{names}: harbor", "'harbor'", "har\"bor", "harbor \u{0} x",
        "\"\u{308}harbor", "🎉", "🎉 harbor", "👩‍👩‍👧 harbor", "1️⃣", "\u{301}", "½", "Ⓐ", "\\", ";DROP TABLE entry;",
        "harbor\nharbor", "ﬁ", "東京", "\u{202E}harbor", "a\u{0}\"b",
    ])
    func oddInputIsNeverAnError(text: String) async throws {
        try await withTranscripts(["a.txt": "the harbor"]) { fixture in
            for hit in try await fixture.index.hits(for: text, company: nil) {
                #expect(try await fixture.index.snippet(of: hit) != nil)
                #expect(try await fixture.index.transcript(of: hit) != nil)
            }
        }
    }

    @Test(arguments: ["-harbor", "harbor -", "🎉 harbor", "harbor*", "(harbor)", "\"harbor", "  harbor  "])
    func signsAroundAWordAreIgnored(text: String) async throws {
        try await withTranscripts(["a.txt": "the harbor", "b.txt": "nothing"]) { fixture in
            try await fixture.expect(text, finds: ["a.txt"])
        }
    }

    @Test(arguments: ["", "   ", "\n\t", "🎉", "- * \"", "\"\"", "…"])
    func inputWithoutLettersOrDigitsListsAllNewestFirst(text: String) async throws {
        try await withSearchFixture { fixture in
            for day in [2, 0, 3, 1] {
                try fixture.write("the harbor", to: "\(day).txt", day: day)
            }
            _ = try await fixture.index.sync()

            #expect(try await fixture.paths(for: text) == ["3.txt", "2.txt", "1.txt", "0.txt"])
        }
    }

    @Test func veryLongInputIsFast() async throws {
        try await withTranscripts(["a.txt": "the harbor"]) { fixture in
            let start = ContinuousClock.now
            for text in [
                String(repeating: "harbor ", count: 100_000), String(repeating: "h", count: 1_000_000),
                String(repeating: "\"", count: 100_000), String(repeating: "a \"b\" ", count: 50_000),
            ] {
                _ = try await fixture.paths(for: text)
            }
            #expect(ContinuousClock.now - start < .seconds(5))
        }
    }

    @Test func timesAndLabelsDoNotMatch() async throws {
        let text = "Weekly (Zoom), 2027-01-15 08:00\n\n[08:41:37] Me: at 9 we go\n[08:42:38] Others: fine\n"
        try await withTranscripts(["2027-01-15 08.00 Weekly.txt": text]) { fixture in
            for missing in ["41", "37", "08:41:37", "\"42 38\"", "2027", "others ", "me "] {
                try await fixture.expect(missing, finds: [])
            }
            try await fixture.expect("9", finds: ["2027-01-15 08.00 Weekly.txt"])
            try await fixture.expect("weekly", finds: ["2027-01-15 08.00 Weekly.txt"])
        }
    }

    @Test func companyFilterAppliesToEveryKindOfSearch() async throws {
        let texts = [
            "top.txt": "harbor garden", "Acme/a.txt": "harbor lake", "Example/b.txt": "harbor garden meeting",
        ]
        try await withTranscripts(texts) { fixture in
            for text in ["", "harbor", "\"harbor lake\"", "harb", "harbor garden"] {
                try await fixture.expect(text, company: "Acme", finds: ["Acme/a.txt"])
            }
            try await fixture.expect("meeti", company: "Acme", finds: [])
            try await fixture.expect("", company: "Gone", finds: [])
            try await fixture.expect("", finds: ["top.txt", "Acme/a.txt", "Example/b.txt"])
        }
    }
}
