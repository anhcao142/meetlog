import Foundation
import MeetlogCore

public enum CompanyFile {
    public static func companies(in folder: URL) throws -> CompanyList? {
        let contents: Data
        do {
            contents = try Data(contentsOf: folder.appending(path: "companies.json", directoryHint: .notDirectory))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        return try JSONDecoder().decode(CompanyList.self, from: contents)
    }
}
