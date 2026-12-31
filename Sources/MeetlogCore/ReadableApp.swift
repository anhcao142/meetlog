public enum ReadableApp: String, CaseIterable, Sendable {
    case chrome = "com.google.Chrome"
    case teams = "com.microsoft.teams2"
    case slack = "com.tinyspeck.slackmacgap"

    public init?(_ app: MeetingApp) {
        guard let match = Self.allCases.first(where: { MeetingApp.matching(bundleID: $0.bundleID) == app }) else {
            return nil
        }
        self = match
    }

    public var bundleID: String { rawValue }

    public func isMuted(microphoneLabel label: String) -> Bool? {
        microphoneLabels.first { label == $0.key || label.hasPrefix("\($0.key) (") }?.value
    }

    public static func isMuted(in windows: [Bool?], before wasMuted: Bool?) -> Bool? {
        if windows.contains(false) { return false }
        if windows.isEmpty || windows.contains(nil) { return wasMuted }
        return true
    }

    // The page of a window that nobody sees is not updated for long, so only a changed label says something new.
    public static func mutes(ofUnseen isMuted: Bool?, lastRead wasMuted: Bool?, isCoveredMeet: Bool) -> [Bool?] {
        if let isMuted, isMuted != wasMuted { return [isMuted] }
        return isCoveredMeet ? [nil] : []
    }

    public func isWalkDue(hasButton: Bool, isMuted: Bool?) -> Bool {
        guard self == .chrome, !hasButton else { return false }
        return isMuted == true
    }

    private var microphoneLabels: [String: Bool] {
        switch self {
        case .chrome: ["Turn on microphone": true, "Turn off microphone": false]
        case .teams: ["Unmute mic": true, "Mute mic": false]
        case .slack: [:]
        }
    }
}
