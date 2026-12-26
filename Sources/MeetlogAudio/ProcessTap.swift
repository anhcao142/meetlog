import CoreAudio
import Foundation

/// Taps the audio output of a set of processes and exposes it as a readable aggregate device.
/// CoreAudio cannot read from a process tap directly, so the tap is wrapped in a private aggregate device.
struct ProcessTap {
    let processObjectIDs: Set<AudioObjectID>
    let deviceID: AudioObjectID
    private let tapID: AudioObjectID

    init(processObjectIDs: Set<AudioObjectID>) throws {
        let description = CATapDescription(monoMixdownOfProcesses: Array(processObjectIDs))
        description.name = "Meetlog"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tapID = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(description, &tapID), "listen to the meeting app")

        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Meetlog",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        do {
            try check(
                AudioHardwareCreateAggregateDevice(composition as CFDictionary, &deviceID),
                "make a device for the meeting app's sound"
            )
        } catch {
            Self.destroy(tapID: tapID)
            throw error
        }
        self.processObjectIDs = processObjectIDs
        self.deviceID = deviceID
        self.tapID = tapID
    }

    func destroy() {
        logCleanupFailure(AudioHardwareDestroyAggregateDevice(deviceID), "destroy the aggregate device")
        Self.destroy(tapID: tapID)
    }

    private static func destroy(tapID: AudioObjectID) {
        logCleanupFailure(AudioHardwareDestroyProcessTap(tapID), "destroy the tap")
    }
}
