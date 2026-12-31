import Foundation

public struct RecordingInfo: Codable, Sendable, Equatable {
    public let appName: String
    public let start: Date

    public init(appName: String, start: Date) {
        self.appName = appName
        self.start = start
    }
}
