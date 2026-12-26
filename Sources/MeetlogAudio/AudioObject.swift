import CoreAudio
import Foundation
import os

let audioLog = Logger(subsystem: "io.github.anhcao142.meetlog", category: "audio")

enum AudioCaptureError: LocalizedError {
    case coreAudio(operation: String, status: OSStatus)
    case noMicrophone
    case unsupportedFormat
    case noSoundArriving

    var errorDescription: String? {
        switch self {
        case .coreAudio(let operation, let status): "Could not \(operation) (error \(status))."
        case .noMicrophone: "No microphone is connected."
        case .unsupportedFormat: "The audio device uses a sound format that is not supported."
        case .noSoundArriving: "The audio device is on but sends no sound."
        }
    }
}

func check(_ status: OSStatus, _ operation: String) throws {
    guard status == noErr else {
        throw AudioCaptureError.coreAudio(operation: operation, status: status)
    }
}

func logCleanupFailure(_ status: OSStatus, _ operation: String) {
    let isObjectGone = status == kAudioHardwareBadObjectError || status == kAudioHardwareBadDeviceError
    guard status != noErr, !isObjectGone else { return }
    audioLog.error("Could not \(operation): \(status)")
}

extension AudioObjectPropertyAddress {
    init(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
        self.init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}

extension AudioObjectID {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    func value<Value: BitwiseCopyable>(of selector: AudioObjectPropertySelector, initial: Value) throws -> Value {
        var address = AudioObjectPropertyAddress(selector)
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        try check(AudioObjectGetPropertyData(self, &address, 0, nil, &size, &value), "read an audio property")
        return value
    }

    func flag(_ selector: AudioObjectPropertySelector) throws -> Bool {
        try value(of: selector, initial: UInt32(0)) != 0
    }

    func string(of selector: AudioObjectPropertySelector) throws -> String {
        var address = AudioObjectPropertyAddress(selector)
        var string: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        try check(AudioObjectGetPropertyData(self, &address, 0, nil, &size, &string), "read an audio property")
        return string?.takeRetainedValue() as String? ?? ""
    }

    func dictionary(of selector: AudioObjectPropertySelector) throws -> [String: Any] {
        var address = AudioObjectPropertyAddress(selector)
        var dictionary: Unmanaged<CFDictionary>?
        var size = UInt32(MemoryLayout<Unmanaged<CFDictionary>?>.size)
        try check(AudioObjectGetPropertyData(self, &address, 0, nil, &size, &dictionary), "read an audio property")
        return dictionary?.takeRetainedValue() as? [String: Any] ?? [:]
    }

    func objectIDs(
        of selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) throws -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(selector, scope: scope)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size), "read an audio list")
        guard size > 0 else { return [] }
        var objectIDs = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        try check(AudioObjectGetPropertyData(self, &address, 0, nil, &size, &objectIDs), "read an audio list")
        return Array(objectIDs.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }
}
