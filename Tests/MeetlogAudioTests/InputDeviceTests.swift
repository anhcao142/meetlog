import CoreAudio
import Testing
@testable import MeetlogAudio

private let defaultDeviceID: AudioObjectID = 99

private func device(
    _ objectID: AudioObjectID,
    canRecord: Bool = true,
    kind: InputDevice.Kind = .physical
) -> InputDevice {
    InputDevice(objectID: objectID, canRecord: canRecord, kind: kind)
}

private func chosenID(from devices: [InputDevice]) -> AudioObjectID {
    InputDevice.microphoneID(among: devices, defaultID: defaultDeviceID)
}

struct InputDeviceTests {
    @Test func deviceOfTheAppWinsOverTheDefault() {
        #expect(chosenID(from: [device(1)]) == 1)
    }

    @Test func firstUsableDeviceIsChosen() {
        #expect(chosenID(from: [device(1, canRecord: false), device(2), device(3)]) == 2)
    }

    @Test func physicalDeviceWinsOverAnAggregate() {
        #expect(chosenID(from: [device(1, kind: .publicAggregate), device(2)]) == 2)
    }

    @Test func publicAggregateIsUsedWhenItIsTheOnlyDevice() {
        #expect(chosenID(from: [device(1, kind: .publicAggregate)]) == 1)
    }

    @Test func defaultIsUsedWhenNoListedDeviceIsANormalInput() {
        #expect(chosenID(from: []) == defaultDeviceID)
        #expect(chosenID(from: [device(1, canRecord: false)]) == defaultDeviceID)
        #expect(chosenID(from: [device(1, kind: .privateAggregate)]) == defaultDeviceID)
    }
}
