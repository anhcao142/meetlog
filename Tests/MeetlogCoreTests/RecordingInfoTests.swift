import Foundation
import MeetlogCore
import Testing

@Suite struct RecordingInfoTests {
    @Test func survivesJSON() throws {
        let info = RecordingInfo(appName: "Zoom", start: Date(timeIntervalSinceReferenceDate: 820_000_000.25))
        let data = try JSONEncoder().encode(info)
        #expect(try JSONDecoder().decode(RecordingInfo.self, from: data) == info)
    }
}
