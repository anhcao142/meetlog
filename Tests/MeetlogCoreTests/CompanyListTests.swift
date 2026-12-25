import Foundation
import MeetlogCore
import Testing

@Suite struct CompanyListTests {
    private static let zoomLink = "https://us02web.zoom.us/j/123456789"
    private static let start = Date(timeIntervalSince1970: 1_798_207_200)

    private let example = """
        {
          "companies": [
            { "folder": "Acme", "emailDomains": ["acme.com", "acme.io"] },
            { "folder": "Example", "emailDomains": ["example.com"], "apps": ["Microsoft Teams"] }
          ]
        }
        """

    private func companies(_ json: String) throws -> CompanyList {
        try JSONDecoder().decode(CompanyList.self, from: Data(json.utf8))
    }

    private func event(link: String = "", hasOtherPeople: Bool = false, emailDomains: [String]) -> CalendarEvent {
        CalendarEvent(
            title: "Planning", start: Self.start, end: Self.start + 1800, linkText: link,
            hasOtherPeople: hasOtherPeople, emailDomains: emailDomains)
    }

    private func folderName(_ json: String, appName: String = "Zoom", event: CalendarEvent?) throws -> String {
        let info = RecordingInfo(appName: appName, start: Self.start)
        return try companies(json).folderName(for: info, event: event)
    }

    @Test(arguments: [
        ("acme.com", "Acme"),
        ("acme.io", "Acme"),
        ("ACME.com", "Acme"),
        ("mail.eu.acme.com", "Acme"),
        ("example.com", "Example"),
        ("notacme.com", "Unsorted"),
        ("acme.com.example.org", "Unsorted"),
        ("com", "Unsorted"),
    ])
    func findsCompanyOfADomain(domain: String, folder: String) throws {
        let meeting = event(hasOtherPeople: true, emailDomains: [domain])
        #expect(try folderName(example, event: meeting) == folder)
    }

    @Test func ignoresLetterCaseInTheFile() throws {
        let json = #"{ "companies": [{ "folder": "Acme", "emailDomains": ["Acme.COM"] }] }"#
        #expect(try folderName(json, event: event(hasOtherPeople: true, emailDomains: ["mail.acme.com"])) == "Acme")
    }

    @Test(arguments: [
        (["example.com", "acme.com"], "Example"),
        (["acme.com", "example.com"], "Acme"),
        (["gmail.com", "acme.com"], "Acme"),
        (["gmail.com"], "Unsorted"),
        ([], "Unsorted"),
    ])
    func firstDomainOfACompanyDecides(domains: [String], folder: String) throws {
        #expect(try folderName(example, event: event(hasOtherPeople: true, emailDomains: domains)) == folder)
    }

    @Test(arguments: [(zoomLink, false), ("", true)])
    func meetingWinsOverTheApp(link: String, hasOtherPeople: Bool) throws {
        let json = """
            { "companies": [
              { "folder": "Example", "apps": ["Zoom"] }, { "folder": "Acme", "emailDomains": ["acme.com"] }
            ] }
            """
        let meeting = event(link: link, hasOtherPeople: hasOtherPeople, emailDomains: ["acme.com"])
        #expect(try folderName(json, event: meeting) == "Acme")
    }

    @Test func appWinsOverFocusTime() throws {
        let focusTime = event(emailDomains: ["acme.com"])
        #expect(try folderName(example, appName: "Microsoft Teams", event: focusTime) == "Example")
        #expect(try folderName(example, event: focusTime) == "Acme")
    }

    @Test(arguments: [
        ("Microsoft Teams", "acme.com", false, nil),
        ("Microsoft Teams", "acme.com", true, "Planning"),
        ("Microsoft Teams", "example.com", false, "Planning"),
        ("Microsoft Teams", "gmail.com", false, "Planning"),
        ("Zoom", "acme.com", false, "Planning"),
    ])
    func focusTimeOfAnotherCompanyGivesNoTitle(
        appName: String, domain: String, hasOtherPeople: Bool, title: String?
    ) throws {
        let info = RecordingInfo(appName: appName, start: Self.start)
        let event = event(hasOtherPeople: hasOtherPeople, emailDomains: [domain])
        #expect(try companies(example).title(for: info, event: event) == title)
    }

    @Test func appDecidesWhenTheEventFitsNoCompany() throws {
        let meeting = event(hasOtherPeople: true, emailDomains: ["gmail.com"])
        #expect(try folderName(example, appName: "Microsoft Teams", event: meeting) == "Example")
        #expect(try folderName(example, appName: "Microsoft Teams", event: nil) == "Example")
    }

    @Test func firstCompanyInTheFileWins() throws {
        let json = """
            { "companies": [
              { "folder": "Acme", "emailDomains": ["acme.com"], "apps": ["Zoom"] },
              { "folder": "Example", "emailDomains": ["mail.acme.com"], "apps": ["Zoom"] }
            ] }
            """
        #expect(try folderName(json, event: event(hasOtherPeople: true, emailDomains: ["mail.acme.com"])) == "Acme")
        #expect(try folderName(json, event: nil) == "Acme")
    }

    @Test func nothingThatFitsIsUnsorted() throws {
        #expect(try folderName(example, event: nil) == "Unsorted")
        #expect(try folderName(#"{ "companies": [] }"#, event: event(emailDomains: ["acme.com"])) == "Unsorted")
    }

    @Test(arguments: [
        ("../x", "-x"),
        ("A/B", "A-B"),
        ("/tmp/x", "-tmp-x"),
        ("..acme", "acme"),
        ("Acme: EU ", "Acme- EU"),
    ])
    func folderNameIsSafe(folder: String, name: String) throws {
        let json = #"{ "companies": [{ "folder": "\#(folder)", "apps": ["Zoom"] }] }"#
        #expect(try folderName(json, event: nil) == name)
    }

    @Test func ignoresUnknownKeys() throws {
        let json = #"{ "version": 2, "companies": [{ "folder": "Acme", "apps": ["Zoom"], "color": "red" }] }"#
        #expect(try folderName(json, event: nil) == "Acme")
    }

    @Test(arguments: [
        "",
        "{}",
        #"{ "companies": [{ "emailDomains": ["acme.com"] }] }"#,
        #"{ "companies": [{ "folder": "Acme", "emailDomains": "acme.com" }] }"#,
        #"{ "companies": [{ "folder": "" }] }"#,
        #"{ "companies": [{ "folder": "Acme" }, { "folder": ".." }] }"#,
    ])
    func rejectsInvalidFile(json: String) {
        #expect(throws: DecodingError.self) { try companies(json) }
    }
}
