import Foundation

public struct CompanyList: Decodable, Sendable {
    private static let unsortedFolderName = "Unsorted"

    private let companies: [Company]

    public func folderName(for info: RecordingInfo, event: CalendarEvent?, workspace: String?) -> String {
        if let workspaceCompany = company(ofWorkspace: workspace) { return workspaceCompany.folderName }
        let eventCompany = event.flatMap { company(for: $0.emailDomains) }
        let appCompany = company(for: info)
        let isMeeting = event?.isMeeting(in: info.appName) ?? false
        let evidence = isMeeting ? [eventCompany, appCompany] : [appCompany, eventCompany]
        return evidence.compactMap(\.self).first?.folderName ?? Self.unsortedFolderName
    }

    public func title(for info: RecordingInfo, event: CalendarEvent, workspace: String?) -> String? {
        guard let eventCompany = company(for: event.emailDomains) else { return event.title }
        let appCompany = event.isMeeting(in: info.appName) ? nil : company(for: info)
        guard let recordingCompany = company(ofWorkspace: workspace) ?? appCompany else { return event.title }
        return eventCompany.folderName == recordingCompany.folderName ? event.title : nil
    }

    private func company(ofWorkspace workspace: String?) -> Company? {
        guard let workspace else { return nil }
        return companies.first { $0.owns(workspace: workspace) }
    }

    private func company(for info: RecordingInfo) -> Company? {
        companies.first { $0.apps.contains(info.appName) }
    }

    private func company(for emailDomains: [String]) -> Company? {
        for domain in emailDomains {
            if let company = companies.first(where: { $0.owns(emailDomain: domain) }) { return company }
        }
        return nil
    }
}

private struct Company: Decodable {
    let folderName: String
    let apps: [String]
    private let emailDomains: [String]
    private let slackWorkspaces: [String]

    private enum CodingKeys: String, CodingKey {
        case folderName = "folder"
        case emailDomains
        case apps
        case slackWorkspaces
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        folderName = Transcript.safeName(try container.decode(String.self, forKey: .folderName))
        guard !folderName.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .folderName, in: container, debugDescription: "The folder name is empty.")
        }
        apps = try container.decodeIfPresent([String].self, forKey: .apps) ?? []
        let domains = try container.decodeIfPresent([String].self, forKey: .emailDomains) ?? []
        emailDomains = domains.map { $0.lowercased() }
        let workspaces = try container.decodeIfPresent([String].self, forKey: .slackWorkspaces) ?? []
        slackWorkspaces = workspaces.map(Self.comparable)
    }

    func owns(emailDomain: String) -> Bool {
        let domain = emailDomain.lowercased()
        return emailDomains.contains { domain == $0 || domain.hasSuffix("." + $0) }
    }

    func owns(workspace: String) -> Bool {
        slackWorkspaces.contains(Self.comparable(workspace))
    }

    private static func comparable(_ workspace: String) -> String {
        workspace.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
