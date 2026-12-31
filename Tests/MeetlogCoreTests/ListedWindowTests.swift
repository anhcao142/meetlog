import CoreGraphics
import MeetlogCore
import Testing

@Suite struct ListedWindowTests {
    private let frame = CGRect(x: 100, y: 50, width: 1000, height: 700)
    private let display = CGRect(x: 0, y: 0, width: 1400, height: 900)

    private func window(
        _ frame: CGRect, processID: Int32 = 2, layer: Int = 0, alpha: Double = 1
    ) -> ListedWindow {
        ListedWindow(processID: processID, frame: frame, layer: layer, alpha: alpha)
    }

    private func isVisible(
        isMain: Bool = true, among windows: [ListedWindow], displays: [CGRect]? = nil
    ) -> Bool {
        ListedWindow.isVisible(
            processID: 1, frame: frame, isMain: isMain, among: windows, displays: displays ?? [display])
    }

    @Test func windowInFrontIsVisible() {
        #expect(isVisible(among: [window(frame, processID: 1), window(frame)]))
    }

    @Test func unlistedWindowIsNotVisible() {
        #expect(!isVisible(among: []))
        #expect(!isVisible(among: [window(frame)]))
        #expect(!isVisible(among: [window(frame.offsetBy(dx: 40, dy: 0), processID: 1)]))
    }

    @Test func frameMayDifferByAPoint() {
        #expect(isVisible(among: [window(frame.offsetBy(dx: 0.5, dy: -0.5), processID: 1)]))
    }

    @Test func coveredWindowIsNotVisible() {
        #expect(!isVisible(among: [window(frame.insetBy(dx: -10, dy: -10)), window(frame, processID: 1)]))
    }

    @Test func partlyCoveredWindowIsVisible() {
        let half = CGRect(x: 100, y: 50, width: 500, height: 700)
        #expect(isVisible(among: [window(half), window(frame, processID: 1)]))
    }

    @Test func windowsCoverTogether() {
        let left = CGRect(x: 100, y: 50, width: 500, height: 700)
        let right = CGRect(x: 600, y: 50, width: 500, height: 700)
        #expect(!isVisible(among: [window(left), window(right, layer: 3), window(frame, processID: 1)]))
    }

    @Test func transparentWindowDoesNotCover() {
        #expect(isVisible(among: [window(frame, alpha: 0.9), window(frame, processID: 1)]))
    }

    @Test func partOutsideEveryDisplayIsNotVisible() {
        let left = CGRect(x: 0, y: 0, width: 600, height: 900)
        let cover = window(CGRect(x: 100, y: 50, width: 500, height: 700))
        let windows = [cover, window(frame, processID: 1)]
        #expect(!isVisible(among: windows, displays: [left]))
        #expect(isVisible(among: windows, displays: [left, CGRect(x: 600, y: 0, width: 600, height: 900)]))
        #expect(isVisible(among: [window(frame, processID: 1)], displays: [left]))
        #expect(!isVisible(among: [window(frame, processID: 1)], displays: []))
    }

    @Test func displayMayLieLeftOfTheMainOne() {
        let window = ListedWindow(processID: 1, frame: frame.offsetBy(dx: -1400, dy: -200), layer: 0, alpha: 1)
        let isVisible = ListedWindow.isVisible(
            processID: 1, frame: frame.offsetBy(dx: -1400, dy: -200), isMain: true, among: [window],
            displays: [display, display.offsetBy(dx: -1400, dy: -200)])
        #expect(isVisible)
    }

    @Test func screenSaverAndLockScreenCover() {
        for layer in [CGWindowLevelForKey(.screenSaverWindow), CGShieldingWindowLevel()] {
            #expect(!isVisible(among: [window(display, layer: Int(layer)), window(frame, processID: 1)]))
        }
    }

    @Test func systemLayersBelowTheScreenSaverDoNotCover() {
        let dockLayer = Int(CGWindowLevelForKey(.dockWindow))
        let screenSaverLayer = Int(CGWindowLevelForKey(.screenSaverWindow))
        for layer in [dockLayer, dockLayer + 3, screenSaverLayer - 1] {
            #expect(isVisible(among: [window(frame, layer: layer), window(frame, processID: 1)]))
        }
    }

    @Test func mainWindowIsTheFrontOneOfTwoWithTheSameFrame() {
        let windows = [window(frame, processID: 1), window(frame, processID: 1)]
        #expect(isVisible(isMain: true, among: windows))
        #expect(!isVisible(isMain: false, among: windows))
    }
}
