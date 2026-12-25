import Foundation

public struct SpeakerReading: Codable, Sendable, Equatable {
    public let time: TimeInterval
    public let people: CallPeople?

    public init(time: TimeInterval, people: CallPeople?) {
        self.time = time
        self.people = people
    }
}

public struct CallPeople: Codable, Sendable, Equatable {
    public let ownNames: Set<String>
    public let otherNames: Set<String>
    public let speakingName: String?

    public init(tiles: [MeetTile], ownNames knownOwnNames: Set<String>) {
        let ownNames = knownOwnNames.union(tiles.filter(\.isOwn).compactMap(\.name))
        self.ownNames = ownNames
        otherNames = Set(tiles.compactMap(\.name)).subtracting(ownNames)
        speakingName = Self.speakingName(in: tiles) { tile in
            tile.isOwn || tile.name.map(ownNames.contains) == true
        }
    }

    private static func speakingName(in tiles: [MeetTile], isOwn: (MeetTile) -> Bool) -> String? {
        let tilesWithSound = tiles.filter { $0.meter == .sound && !isOwn($0) }
        if !tilesWithSound.isEmpty { return onlyName(of: tilesWithSound) }
        let lastSpeakers = tiles.filter(\.isLastSpeaker)
        let areOthersWithCamera = lastSpeakers.allSatisfy { $0.meter == .none && !isOwn($0) }
        return areOthersWithCamera ? onlyName(of: lastSpeakers) : nil
    }

    private static func onlyName(of tiles: [MeetTile]) -> String? {
        guard let name = tiles.first?.name else { return nil }
        return tiles.allSatisfy { $0.name == name } ? name : nil
    }
}
