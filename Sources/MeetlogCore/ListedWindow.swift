import CoreGraphics

public struct ListedWindow: Sendable {
    private static let gridCount = 20
    // The Dock and Notification Center keep a transparent window over the whole screen, listed with alpha 1.
    private static let transparentLayers =
        Int(CGWindowLevelForKey(.dockWindow))..<Int(CGWindowLevelForKey(.screenSaverWindow))

    let processID: Int32
    let frame: CGRect
    let layer: Int
    let alpha: Double

    public init(processID: Int32, frame: CGRect, layer: Int, alpha: Double) {
        self.processID = processID
        self.frame = frame
        self.layer = layer
        self.alpha = alpha
    }

    public static func isVisible(
        processID: Int32,
        frame: CGRect,
        isMain: Bool,
        among windowsFrontToBack: [ListedWindow],
        displays: [CGRect]
    ) -> Bool {
        let matches = windowsFrontToBack.indices.filter { index in
            let window = windowsFrontToBack[index]
            return window.processID == processID && isSame(window.frame, frame)
        }
        // Two windows of one app can have the same frame, and the main window is the front one.
        guard let position = isMain ? matches.first : matches.last else { return false }
        let covers = windowsFrontToBack[..<position].filter(\.isOpaque).map(\.frame)
        let pointsOnDisplays = gridPoints(in: frame).filter { isPoint($0, inAny: displays) }
        return pointsOnDisplays.contains { !isPoint($0, inAny: covers) }
    }

    private var isOpaque: Bool { alpha >= 1 && !Self.transparentLayers.contains(layer) }

    private static func isSame(_ first: CGRect, _ second: CGRect) -> Bool {
        let differences = [
            first.minX - second.minX,
            first.minY - second.minY,
            first.width - second.width,
            first.height - second.height,
        ]
        return differences.allSatisfy { abs($0) <= 1 }
    }

    private static func isPoint(_ point: CGPoint, inAny frames: [CGRect]) -> Bool {
        frames.contains { $0.contains(point) }
    }

    private static func gridPoints(in frame: CGRect) -> [CGPoint] {
        var points: [CGPoint] = []
        for row in 0..<gridCount {
            for column in 0..<gridCount {
                let x = frame.minX + frame.width * (CGFloat(column) + 0.5) / CGFloat(gridCount)
                let y = frame.minY + frame.height * (CGFloat(row) + 0.5) / CGFloat(gridCount)
                points.append(CGPoint(x: x, y: y))
            }
        }
        return points
    }
}
