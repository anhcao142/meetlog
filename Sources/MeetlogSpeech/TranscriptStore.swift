import Foundation
import MeetlogCore

public enum TranscriptStore {
    public static func save(
        _ segments: [Segment],
        info: RecordingInfo,
        in folder: URL,
        timeZone: TimeZone
    ) throws -> URL {
        let hasText = segments.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var document = Transcript.document(segments, info: info, timeZone: timeZone)
        if !hasText {
            document += "\nNo speech was found.\n"
        }
        let fileName = Transcript.fileName(info, timeZone: timeZone)

        try PrivateFile.createFolder(at: folder)
        let draft = folder.appending(path: ".\(UUID().uuidString)", directoryHint: .notDirectory)
        do {
            try PrivateFile.create(at: draft, contents: Data(document.utf8))
            try PrivateFile.flush(draft)
            let file = try moveToFreeName(draft, fileName: fileName, in: folder)
            try PrivateFile.flush(folder)
            return file
        } catch {
            try? FileManager.default.removeItem(at: draft)
            throw error
        }
    }

    private static func moveToFreeName(_ draft: URL, fileName: String, in folder: URL) throws -> URL {
        let baseName = (fileName as NSString).deletingPathExtension
        var file = folder.appending(path: fileName, directoryHint: .notDirectory)
        var copyNumber = 2
        while true {
            do {
                try FileManager.default.moveItem(at: draft, to: file)
                return file
            } catch CocoaError.fileWriteFileExists {
                file = folder.appending(path: "\(baseName) \(copyNumber).txt", directoryHint: .notDirectory)
                copyNumber += 1
            }
        }
    }
}
