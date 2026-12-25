import Foundation
import IOKit.pwr_mgt
import Testing

@testable import MeetlogAudio

@Suite(.serialized) struct CallMarkerTests {
    @Test(arguments: CallMarker.assertionNames)
    func assertionOfThisProcessIsRead(name: String) throws {
        #expect(try !CallMarker.holderPIDs().contains(getpid()))

        var assertionID = IOPMAssertionID(kIOPMNullAssertionID)
        let status = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            name as CFString,
            &assertionID
        )
        try #require(status == kIOReturnSuccess)
        let holderPIDs = Result { try CallMarker.holderPIDs() }
        #expect(IOPMAssertionRelease(assertionID) == kIOReturnSuccess)

        #expect(try holderPIDs.get().contains(getpid()))
        #expect(try !CallMarker.holderPIDs().contains(getpid()))
    }
}
