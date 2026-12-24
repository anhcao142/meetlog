import Foundation
import MeetlogSpeech
import System

enum InstanceLock {
    // The file stays open on purpose: macOS frees the lock when the process ends, also after a crash.
    static func acquire(in folder: URL) throws -> Bool {
        try PrivateFile.createFolder(at: folder)
        let lockFile = folder.appending(path: ".lock", directoryHint: .notDirectory)
        let descriptor = try FileDescriptor.open(
            FilePath(lockFile.path(percentEncoded: false)),
            .readWrite,
            options: [.create, .closeOnExec],
            permissions: .ownerReadWrite)
        if flock(descriptor.rawValue, LOCK_EX | LOCK_NB) == 0 {
            return true
        }
        let lockError = Errno(rawValue: errno)
        try descriptor.close()
        guard lockError == .wouldBlock else { throw lockError }
        return false
    }
}
