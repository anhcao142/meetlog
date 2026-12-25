import Foundation
import System

public enum PrivateFile {
    static func create(at url: URL, contents: Data) throws {
        let file = try FileDescriptor.open(
            FilePath(url.path(percentEncoded: false)),
            .writeOnly,
            options: [.create, .exclusiveCreate],
            permissions: .ownerReadWrite
        )
        _ = try file.closeAfter {
            try file.writeAll(contents)
        }
    }

    static func append(_ contents: Data, to url: URL) throws {
        let file = try FileDescriptor.open(
            FilePath(url.path(percentEncoded: false)),
            .writeOnly,
            options: [.create, .append],
            permissions: .ownerReadWrite
        )
        _ = try file.closeAfter {
            try file.writeAll(contents)
        }
    }

    static func flush(_ url: URL) throws {
        let item = try FileDescriptor.open(FilePath(url.path(percentEncoded: false)), .readOnly)
        try item.closeAfter {
            // fsync leaves the data in the drive's own cache, which a power loss clears.
            guard fcntl(item.rawValue, F_FULLFSYNC) != -1 else { throw Errno(rawValue: errno) }
        }
    }

    public static func createFolder(at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }
}
