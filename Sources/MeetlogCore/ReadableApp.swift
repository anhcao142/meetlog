public enum ReadableApp: String, CaseIterable, Sendable {
    case chrome = "com.google.Chrome"
    case teams = "com.microsoft.teams2"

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

    public func isWalkDue(hasButton: Bool, isMuted: Bool?, isButtonElsewhere: Bool) -> Bool {
        if hasButton || isMuted != true { return false }
        return self == .chrome || !isButtonElsewhere
    }

    private var microphoneLabels: [String: Bool] {
        switch self {
        case .chrome: ["Turn on microphone": true, "Turn off microphone": false]
        case .teams: ["Unmute mic": true, "Mute mic": false]
        }
    }
}
