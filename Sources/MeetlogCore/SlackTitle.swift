public struct SlackTitle {
    let page: String
    let workspace: String
    let isMain: Bool

    init?(_ title: String) {
        var parts = title.split(separator: " - ")
        guard let app = parts.last else { return nil }
        // Slack marks the main window with "[Main] 🏠" while a call has its own window.
        isMain = app.wholeMatch(of: /Slack \[Main\](?: \W+)?/) != nil
        // Slack adds a sign such as "🔊" to the end of the title while it plays sound.
        guard isMain || app.wholeMatch(of: /Slack(?: \W)?/) != nil else { return nil }
        parts.removeLast()
        if let part = parts.last, part.wholeMatch(of: /\d+ new items?/) != nil {
            parts.removeLast()
        }
        guard parts.count > 1 else { return nil }
        workspace = String(parts.removeLast())
        page = parts.joined(separator: " - ")
    }

    public static func workspace(in title: String) -> String? {
        guard let title = SlackTitle(title), !title.isMain else { return nil }
        return title.workspace
    }

    var directMessageName: String? {
        // A group chat may have a title like a direct message, with a comma between the names.
        guard !page.contains(",") else { return nil }
        // Slack puts "! " or "* " in front of a chat with unread messages.
        return page.wholeMatch(of: /(?:[!*] )?(.+) \(DM\)/).map { String($0.1) }
    }
}
