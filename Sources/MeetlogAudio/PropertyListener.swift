import CoreAudio
import Dispatch
import Synchronization

private struct Handler {
    let queue: DispatchQueue
    let onChange: @Sendable () -> Void
}

private struct HandlerTable {
    var lastID: UInt = 0
    var handlers: [UInt: Handler] = [:]
}

private let table = Mutex(HandlerTable())

private let dispatchChange: AudioObjectPropertyListenerProc = { _, _, _, clientData in
    let handlerID = UInt(bitPattern: clientData)
    if let handler = table.withLock({ $0.handlers[handlerID] }) {
        handler.queue.async(execute: handler.onChange)
    }
    return noErr
}

/// Listens for changes to a CoreAudio property and stops listening when deallocated.
/// Uses the function-based CoreAudio API with a numeric ID because Swift passes a new block object to
/// AudioObjectRemovePropertyListenerBlock on each call, leaving the listener active without an error.
final class PropertyListener {
    private let objectID: AudioObjectID
    private let selector: AudioObjectPropertySelector
    private let scope: AudioObjectPropertyScope
    private let handlerID: UInt

    init(
        _ objectID: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        queue: DispatchQueue,
        onChange: @escaping @Sendable () -> Void
    ) {
        self.objectID = objectID
        self.selector = selector
        self.scope = scope
        handlerID = table.withLock {
            $0.lastID += 1
            $0.handlers[$0.lastID] = Handler(queue: queue, onChange: onChange)
            return $0.lastID
        }
        var address = AudioObjectPropertyAddress(selector, scope: scope)
        let clientData = UnsafeMutableRawPointer(bitPattern: handlerID)
        let status = AudioObjectAddPropertyListener(objectID, &address, dispatchChange, clientData)
        if status != noErr {
            audioLog.error("Could not listen to property \(selector) of object \(objectID): \(status)")
        }
    }

    deinit {
        table.withLock { $0.handlers[handlerID] = nil }
        var address = AudioObjectPropertyAddress(selector, scope: scope)
        let clientData = UnsafeMutableRawPointer(bitPattern: handlerID)
        let status = AudioObjectRemovePropertyListener(objectID, &address, dispatchChange, clientData)
        logCleanupFailure(status, "stop listening to property \(selector)")
    }
}
