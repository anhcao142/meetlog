import CoreAudio
import Foundation

struct DeviceReader {
    let deviceID: AudioObjectID
    let sampleRate: Double
    private let procID: AudioDeviceIOProcID

    init(
        deviceID: AudioObjectID,
        sampleRate: Double,
        queue: DispatchQueue,
        onBuffer: @escaping (UnsafeMutableAudioBufferListPointer, UInt64) -> Void
    ) throws {
        var createdID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&createdID, deviceID, queue) { _, input, inputTime, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let time = inputTime.pointee
            let hostTime = time.mFlags.contains(.hostTimeValid) ? time.mHostTime : AudioGetCurrentHostTime()
            onBuffer(buffers, hostTime)
        }
        try check(status, "read from the audio device")
        guard let procID = createdID else { throw AudioCaptureError.unsupportedFormat }
        self.deviceID = deviceID
        self.sampleRate = sampleRate
        self.procID = procID
        do {
            try check(AudioDeviceStart(deviceID, procID), "start the audio device")
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        logCleanupFailure(AudioDeviceStop(deviceID, procID), "stop the audio device")
        logCleanupFailure(AudioDeviceDestroyIOProcID(deviceID, procID), "stop reading from the audio device")
    }
}
