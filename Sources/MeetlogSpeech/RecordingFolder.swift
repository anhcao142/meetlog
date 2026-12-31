import Foundation
import MeetlogCore

public struct RecordingFolder: Sendable, Hashable {
    public let url: URL

    public var meFile: URL { url.appending(path: "me.pcm", directoryHint: .notDirectory) }
    public var othersFile: URL { url.appending(path: "others.pcm", directoryHint: .notDirectory) }
    var speakersFile: URL { url.appending(path: "speakers.jsonl", directoryHint: .notDirectory) }
    private var infoFile: URL { url.appending(path: "info.json", directoryHint: .notDirectory) }

    public static func create(in root: URL, info: RecordingInfo) throws -> RecordingFolder {
        let folder = RecordingFolder(url: root.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        let encodedInfo = try JSONEncoder().encode(info)
        try PrivateFile.createFolder(at: folder.url)
        do {
            try PrivateFile.create(at: folder.infoFile, contents: encodedInfo)
        } catch {
            try? folder.delete()
            throw error
        }
        return folder
    }

    public static func unfinished(in root: URL) throws -> [RecordingFolder] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .creationDateKey]
        let items: [URL]
        do {
            items = try FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: Array(keys),
                options: .skipsHiddenFiles
            )
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }

        var datedFolders: [(folder: RecordingFolder, creation: Date)] = []
        for item in items {
            let values = try item.resourceValues(forKeys: keys)
            guard values.isDirectory == true else { continue }
            let url = root.appending(path: item.lastPathComponent, directoryHint: .isDirectory)
            datedFolders.append((RecordingFolder(url: url), values.creationDate ?? .distantPast))
        }
        return datedFolders.sorted { $0.creation < $1.creation }.map(\.folder)
    }

    public func info() throws -> RecordingInfo {
        try JSONDecoder().decode(RecordingInfo.self, from: Data(contentsOf: infoFile))
    }

    public func delete() throws {
        // These go first: a folder that lost only its info.json would keep the audio and the names forever.
        for file in [meFile, othersFile, speakersFile] {
            do {
                try FileManager.default.removeItem(at: file)
            } catch CocoaError.fileNoSuchFile {
                continue
            }
        }
        try FileManager.default.removeItem(at: url)
    }
}
