import CoreAudio
import Foundation
import Synchronization
import Testing
@testable import MeetlogAudio

private func makeAndDestroyPrivateDevice() throws {
    let composition: [String: Any] = [
        kAudioAggregateDeviceNameKey: "Meetlog test",
        kAudioAggregateDeviceUIDKey: UUID().uuidString,
        kAudioAggregateDeviceIsPrivateKey: true,
    ]
    var deviceID = AudioObjectID(kAudioObjectUnknown)
    try check(AudioHardwareCreateAggregateDevice(composition as CFDictionary, &deviceID), "make a device")
    Thread.sleep(forTimeInterval: 0.3)
    try check(AudioHardwareDestroyAggregateDevice(deviceID), "destroy a device")
    Thread.sleep(forTimeInterval: 0.3)
}

struct PropertyListenerTests {
    @Test func releasedListenerIsNotCalledAnymore() throws {
        let queue = DispatchQueue(label: "listener test")
        let callCount = Mutex(0)
        var listener: PropertyListener? = PropertyListener(.system, kAudioHardwarePropertyDevices, queue: queue) {
            callCount.withLock { $0 += 1 }
        }
        try makeAndDestroyPrivateDevice()
        let countWhileListening = queue.sync { callCount.withLock { $0 } }
        #expect(countWhileListening > 0)
        #expect(listener != nil)

        listener = nil
        try makeAndDestroyPrivateDevice()
        #expect(queue.sync { callCount.withLock { $0 } } == countWhileListening)
    }
}
