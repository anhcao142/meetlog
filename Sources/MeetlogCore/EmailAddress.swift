import Foundation

public enum EmailAddress {
    public static func domain(of address: String) -> String? {
        address.wholeMatch(of: /[^@\s]+@([^@\s]+)/).map { String($0.1) }
    }

    public static func domain(ofMailto url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        guard components.scheme?.lowercased() == "mailto" else { return nil }
        return domain(of: components.path)
    }
}
