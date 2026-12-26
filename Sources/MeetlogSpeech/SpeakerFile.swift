import Foundation
import MeetlogCore

public struct SpeakerFile: Sendable {
    private static let repeatInterval: TimeInterval = 1.5

    private let url: URL
    private var lastReading: SpeakerReading?

    public init(folder: RecordingFolder) {
        url = folder.speakersFile
    }

    public mutating func add(_ reading: SpeakerReading) throws {
        guard isDue(reading) else { return }
        let line = try JSONEncoder().encode(reading) + Data("\n".utf8)
        try PrivateFile.append(line, to: url)
        lastReading = reading
    }

    public static func readings(in folder: RecordingFolder) throws -> [SpeakerReading] {
        let contents: Data
        do {
            contents = try Data(contentsOf: folder.speakersFile)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        let decoder = JSONDecoder()
        // A crash can leave a half-written last line.
        return contents.split(separator: UInt8(ascii: "\n")).compactMap { line in
            try? decoder.decode(SpeakerReading.self, from: line)
        }
    }

    private func isDue(_ reading: SpeakerReading) -> Bool {
        guard let lastReading else { return true }
        let isChanged =
            lastReading.people != reading.people
            || lastReading.meetCode != reading.meetCode
            || lastReading.isMuted != reading.isMuted
            || lastReading.soundTabTitle != reading.soundTabTitle
            || lastReading.workspace != reading.workspace
        return isChanged || reading.time - lastReading.time >= Self.repeatInterval
    }
}
