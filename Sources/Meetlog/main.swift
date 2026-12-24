import AppKit
import os

let recordingsURL = URL.applicationSupportDirectory.appending(path: "Meetlog/Recordings", directoryHint: .isDirectory)
do {
    guard try InstanceLock.acquire(in: recordingsURL) else {
        logger.notice("Another copy of Meetlog is running")
        exit(EXIT_SUCCESS)
    }
} catch {
    logger.error("Recordings folder could not be locked: \(error, privacy: .public)")
    exit(EXIT_FAILURE)
}

let appDelegate = AppDelegate(recordingsURL: recordingsURL)
NSApplication.shared.delegate = appDelegate
NSApplication.shared.run()
