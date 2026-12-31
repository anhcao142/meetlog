import Foundation
import MeetlogCore
import Testing

@Suite struct EmailAddressTests {
    @Test(arguments: [
        ("alice@acme.com", "acme.com"),
        ("alice.b+calendar@Mail.Acme.com", "Mail.Acme.com"),
        ("iCloud", nil),
        ("", nil),
        ("@acme.com", nil),
        ("alice@", nil),
        ("Lunch @ acme.com", nil),
        ("alice@acme.com, ben@example.com", nil),
    ])
    func findsDomainOfAnAddress(text: String, domain: String?) {
        #expect(EmailAddress.domain(of: text) == domain)
    }

    @Test(arguments: [
        ("mailto:alice@acme.com", "acme.com"),
        ("MAILTO:alice%40acme.com", "acme.com"),
        ("mailto:alice@acme.com?subject=Hello", "acme.com"),
        ("mailto:", nil),
        ("https://alice@acme.com/principals/alice", nil),
        ("/principals/alice@acme.com", nil),
    ])
    func findsDomainOfAMailtoURL(text: String, domain: String?) throws {
        let url = try #require(URL(string: text))
        #expect(EmailAddress.domain(ofMailto: url) == domain)
    }
}
