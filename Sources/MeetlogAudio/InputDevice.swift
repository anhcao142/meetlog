import CoreAudio
import Foundation

struct InputDevice {
    enum Kind {
        case physical
        case publicAggregate
        case privateAggregate
    }

    let objectID: AudioObjectID
    let canRecord: Bool
    let kind: Kind

    static func microphoneID(among devices: [InputDevice], defaultID: AudioObjectID) -> AudioObjectID {
        let usable = devices.filter { $0.canRecord && $0.kind != .privateAggregate }
        let chosen = usable.first { $0.kind == .physical } ?? usable.first
        return chosen?.objectID ?? defaultID
    }
}

extension InputDevice {
    init(objectID: AudioObjectID) {
        self.objectID = objectID
        canRecord = Self.canRecord(from: objectID)
        kind = Self.kind(of: objectID)
    }

    private static func canRecord(from objectID: AudioObjectID) -> Bool {
        let isAlive = (try? objectID.flag(kAudioDevicePropertyDeviceIsAlive)) ?? false
        guard isAlive else { return false }
        let streamIDs = try? objectID.objectIDs(of: kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        return streamIDs?.isEmpty == false
    }

    private static func kind(of objectID: AudioObjectID) -> Kind {
        let transport = try? objectID.value(of: kAudioDevicePropertyTransportType, initial: UInt32(0))
        guard transport == kAudioDeviceTransportTypeAggregate else { return .physical }
        let composition = try? objectID.dictionary(of: kAudioAggregateDevicePropertyComposition)
        let isPublic = composition.map { $0[kAudioAggregateDeviceIsPrivateKey] as? Bool != true } ?? false
        return isPublic ? .publicAggregate : .privateAggregate
    }
}
