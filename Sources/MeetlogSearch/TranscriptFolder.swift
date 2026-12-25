import Foundation

struct TranscriptFile: Equatable {
    let path: String
    let company: String?
    let size: Int64
    let modification: Date
}

struct TranscriptFolder {
    private static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey,
    ]

    private(set) var companies: [String] = []
    private(set) var files: [TranscriptFile] = []

    init(url: URL) throws {
        let items: [URL]
        do {
            items = try Self.items(in: url)
        } catch CocoaError.fileReadNoSuchFile {
            return
        }
        for item in items {
            guard let values = try? item.resourceValues(forKeys: Self.keys) else { continue }
            let mayBeFolder = values.isDirectory == true || values.isSymbolicLink == true
            if mayBeFolder {
                addCompany(item.lastPathComponent, in: url)
            } else {
                addFile(item, path: item.lastPathComponent, company: nil)
            }
        }
    }

    private mutating func addCompany(_ name: String, in url: URL) {
        let folder = url.appending(path: name, directoryHint: .isDirectory)
        guard let items = try? Self.items(in: folder) else { return }
        companies.append(name)
        for item in items {
            addFile(item, path: "\(name)/\(item.lastPathComponent)", company: name)
        }
    }

    private mutating func addFile(_ url: URL, path: String, company: String?) {
        guard url.pathExtension.lowercased() == "txt",
            let values = try? url.resourceValues(forKeys: Self.keys),
            values.isRegularFile == true,
            let size = values.fileSize,
            let modification = values.contentModificationDate
        else { return }
        files.append(TranscriptFile(path: path, company: company, size: Int64(size), modification: modification))
    }

    private static func items(in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: folder.resolvingSymlinksInPath(), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
    }
}
