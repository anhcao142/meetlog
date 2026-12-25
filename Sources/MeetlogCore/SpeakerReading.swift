import Foundation

public struct SpeakerReading: Codable, Sendable, Equatable {
    public let time: TimeInterval
    public let people: CallPeople?

    public init(time: TimeInterval, people: CallPeople?) {
        self.time = time
        self.people = people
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

    public init(tiles: [MeetTile], ownNames knownOwnNames: Set<String>) {
        let ownNames = knownOwnNames.union(tiles.filter(\.isOwn).compactMap(\.name))
        self.ownNames = ownNames
        otherNames = Set(tiles.compactMap(\.name)).subtracting(ownNames)
        activeSpeaker = Self.activeSpeaker(in: tiles) { tile in
            tile.isOwn || tile.name.map(ownNames.contains) == true
        }
    }

    private static func activeSpeaker(in tiles: [MeetTile], isOwn: (MeetTile) -> Bool) -> ActiveSpeaker? {
        let tilesWithSound = tiles.filter { $0.meter == .sound && !isOwn($0) }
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
