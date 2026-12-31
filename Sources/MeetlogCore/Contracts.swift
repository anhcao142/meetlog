import Foundation

public enum Speaker: String, Sendable, CaseIterable {
    case me = "Me"
    case others = "Others"
    case note = "Note"
}

public struct Segment: Sendable, Equatable {
    public let speaker: Speaker
    public let name: String?
    public let start: TimeInterval
    public let end: TimeInterval
    public let text: String

    public init(speaker: Speaker, name: String? = nil, start: TimeInterval, end: TimeInterval, text: String) {
        self.speaker = speaker
        self.name = name
        self.start = start
        self.end = end
        self.text = text
    }
}

public enum PCMFormat {
    public static let sampleRate = 16_000
    public static let bytesPerSample = 2
}
