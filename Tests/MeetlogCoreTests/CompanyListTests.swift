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

    private func folderName(
        _ json: String, appName: String = "Zoom", event: CalendarEvent?, workspace: String? = nil
    ) throws -> String {
        let info = RecordingInfo(appName: appName, start: Self.start)
        return try companies(json).folderName(for: info, event: event, workspace: workspace)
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
        #expect(try companies(example).title(for: info, event: event, workspace: nil) == title)
    }

    private let slackExample = """
        {
          "companies": [
            { "folder": "Acme", "emailDomains": ["acme.com"], "slackWorkspaces": [" Acme Team ", "Acme Labs"] },
            { "folder": "Example", "emailDomains": ["example.com"], "apps": ["Slack"] }
          ]
        }
        """

    @Test(arguments: [
        ("Acme Team", "Acme"),
        ("Acme Labs", "Acme"),
        (" ACME team ", "Acme"),
        ("Acme", "Example"),
        ("Other Team", "Example"),
        (nil, "Example"),
    ])
    func workspaceOfACompanyWinsOverMeetingAndApp(workspace: String?, folder: String) throws {
        let meeting = event(hasOtherPeople: true, emailDomains: ["example.com"])
        for event in [meeting, nil] {
            #expect(try folderName(slackExample, appName: "Slack", event: event, workspace: workspace) == folder)
        }
    }

    @Test func unlistedWorkspaceIsUnsorted() throws {
        #expect(try folderName(example, appName: "Slack", event: nil, workspace: "Other Team") == "Unsorted")
    }

    @Test(arguments: [
        ("Acme Team", "example.com", true, nil),
        ("Acme Team", "example.com", false, nil),
        ("Acme Team", "acme.com", true, "Planning"),
        ("Acme Team", "acme.com", false, "Planning"),
        ("Acme Team", "gmail.com", true, "Planning"),
        ("Acme Team", "gmail.com", false, "Planning"),
        ("Other Team", "acme.com", true, "Planning"),
        ("Other Team", "acme.com", false, nil),
        ("Other Team", "example.com", false, "Planning"),
    ])
    func eventOfAnotherCompanyThanTheWorkspaceGivesNoTitle(
        workspace: String, domain: String, hasOtherPeople: Bool, title: String?
    ) throws {
        let info = RecordingInfo(appName: "Slack", start: Self.start)
        let event = event(hasOtherPeople: hasOtherPeople, emailDomains: [domain])
        #expect(try companies(slackExample).title(for: info, event: event, workspace: workspace) == title)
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
        #"{ "companies": [{ "folder": "Acme", "slackWorkspaces": "Acme Team" }] }"#,
        #"{ "companies": [{ "folder": "" }] }"#,
        #"{ "companies": [{ "folder": "Acme" }, { "folder": ".." }] }"#,
    ])
    func rejectsInvalidFile(json: String) {
        #expect(throws: DecodingError.self) { try companies(json) }
    }
}
