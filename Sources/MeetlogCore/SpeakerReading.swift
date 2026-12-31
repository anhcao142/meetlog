import Foundation

public struct SpeakerReading: Codable, Sendable, Equatable {
    private static let holdLimit: TimeInterval = 2

    public let time: TimeInterval
    public let people: CallPeople?
    public let meetCode: String?
    public let isMuted: Bool?
    public let soundTabTitle: String?
    public let workspace: String?

    public init(
        time: TimeInterval,
        people: CallPeople?,
        meetCode: String?,
        isMuted: Bool? = nil,
        soundTabTitle: String? = nil,
        workspace: String? = nil
    ) {
        self.time = time
        self.people = people
        self.meetCode = meetCode
        self.isMuted = isMuted
        self.soundTabTitle = soundTabTitle
        self.workspace = workspace
    }

    public static func meetCode(in readings: [SpeakerReading]) -> String? {
        longestHeld(\.meetCode, in: readings)
    }

    public static func workspace(in readings: [SpeakerReading]) -> String? {
        longestHeld(\.workspace, in: readings)
    }

    private static func longestHeld(
        _ value: (SpeakerReading) -> String?, in readings: [SpeakerReading]
    ) -> String? {
        var durations: [String: TimeInterval] = [:]
        for (index, reading) in readings.enumerated() {
            guard let value = value(reading) else { continue }
            durations[value, default: 0] += holdTime(at: index, in: readings)
        }
        return durations.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }

    static func holdTime(at index: Int, in readings: [SpeakerReading]) -> TimeInterval {
        guard index + 1 < readings.count else { return holdLimit }
        return min(holdLimit, readings[index + 1].time - readings[index].time)
    }
}

struct ReadingSpan {
    // Meet marks a speaker 0.5 to 0.9 s after the speech starts.
    private static let readingDelay: TimeInterval = 0.6

    let reading: SpeakerReading
    let start: TimeInterval
    let end: TimeInterval

    static func spans(of readings: [SpeakerReading]) -> [ReadingSpan] {
        readings.enumerated().map { index, reading in
            let start = reading.time - readingDelay
            return ReadingSpan(
                reading: reading, start: start, end: start + SpeakerReading.holdTime(at: index, in: readings))
        }
    }

    static func durations(
        of spans: [ReadingSpan], in segment: Segment, by key: (SpeakerReading) -> String?
    ) -> [String: TimeInterval] {
        var durations: [String: TimeInterval] = [:]
        for span in spans {
            let overlap = min(span.end, segment.end) - max(span.start, segment.start)
            guard overlap > 0, let key = key(span.reading) else { continue }
            durations[key, default: 0] += overlap
        }
        return durations
    }
}

public struct ActiveSpeaker: Codable, Sendable, Equatable {
    public enum Evidence: String, Codable, Sendable {
        case meter
        case lastSpeakerMark
    }

    public let name: String
    public let evidence: Evidence
}

public struct CallPeople: Codable, Sendable, Equatable {
    public let ownNames: Set<String>
    public let otherNames: Set<String>
    public let activeSpeaker: ActiveSpeaker?
    /// Also true when several people speak at once, while activeSpeaker is nil then.
    public let hasMeterSound: Bool?
    /// Beside a shared screen Meet shows only a few of the people, so the names on the page may not be all.
    public let smallOtherNames: Set<String>?

    public init(tiles: [MeetTile], ownNames knownOwnNames: Set<String>) {
        let ownNames = knownOwnNames.union(Self.ownSmallTileName(in: tiles, knownOwnNames: knownOwnNames))
        self.ownNames = ownNames
        let isOwn = { (tile: MeetTile) in tile.name.map(ownNames.contains) == true }
        let isUserShown = tiles.contains(where: isOwn)
        let surelyOthers = tiles.filter { isUserShown || !$0.isSmall }
        otherNames = Set(surelyOthers.compactMap(\.name)).subtracting(ownNames)
        smallOtherNames = Set(tiles.filter(\.isSmall).compactMap(\.name)).subtracting(ownNames)
        let tilesWithSound = tiles.filter { $0.meter == .sound && !isOwn($0) }
        hasMeterSound = !tilesWithSound.isEmpty
        activeSpeaker = Self.activeSpeaker(in: tiles, tilesWithSound: tilesWithSound, isOwn: isOwn)
    }

    init(otherNames: Set<String>) {
        ownNames = []
        self.otherNames = otherNames
        activeSpeaker = nil
        hasMeterSound = nil
        smallOtherNames = nil
    }

    // Beside a shared screen Meet shows the other people in small tiles too, not only the user.
    private static func ownSmallTileName(in tiles: [MeetTile], knownOwnNames: Set<String>) -> Set<String> {
        let names = Set(tiles.compactMap(\.name))
        let smallTiles = tiles.filter(\.isSmall)
        let hasNamelessTile = tiles.contains { $0.name == nil }
        guard names.isDisjoint(with: knownOwnNames), smallTiles.count == 1, !hasNamelessTile else { return [] }
        return Set(smallTiles.compactMap(\.name))
    }

    private static func activeSpeaker(
        in tiles: [MeetTile], tilesWithSound: [MeetTile], isOwn: (MeetTile) -> Bool
    ) -> ActiveSpeaker? {
        if !tilesWithSound.isEmpty {
            return onlyName(of: tilesWithSound).map { ActiveSpeaker(name: $0, evidence: .meter) }
        }
        let lastSpeakers = tiles.filter(\.isLastSpeaker)
        let areOthersWithCamera = lastSpeakers.allSatisfy { $0.meter == .none && !isOwn($0) }
        guard areOthersWithCamera else { return nil }
        return onlyName(of: lastSpeakers).map { ActiveSpeaker(name: $0, evidence: .lastSpeakerMark) }
    }

    private static func onlyName(of tiles: [MeetTile]) -> String? {
        guard let name = tiles.first?.name else { return nil }
        return tiles.allSatisfy { $0.name == name } ? name : nil
    }
}
