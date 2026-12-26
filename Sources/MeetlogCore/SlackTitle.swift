public enum SlackTitle {
    public static func workspace(in title: String) -> String? {
        var parts = title.split(separator: " - ")
        guard parts.last == "Slack" else { return nil }
        parts.removeLast()
        if let part = parts.last, part.wholeMatch(of: /\d+ new items?/) != nil {
            parts.removeLast()
        }
        guard parts.count > 1 else { return nil }
        return parts.last.map(String.init)
    }
}
