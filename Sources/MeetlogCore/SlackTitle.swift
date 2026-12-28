public enum SlackTitle {
    public static func workspace(in title: String) -> String? {
        var parts = title.split(separator: " - ")
        // Slack adds a sign such as "🔊" to the end of the title while it plays sound.
        guard let app = parts.last, app.wholeMatch(of: /Slack(?: \W)?/) != nil else { return nil }
        parts.removeLast()
        if let part = parts.last, part.wholeMatch(of: /\d+ new items?/) != nil {
            parts.removeLast()
        }
        guard parts.count > 1 else { return nil }
        return parts.last.map(String.init)
    }
}
