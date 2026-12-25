import Foundation

public enum ChromeTab {
    private static let soundState = " - Audio playing"
    private static let meetTitle = "Meet"

    public static func soundTitle(label: String) -> String? {
        guard let state = label.range(of: soundState, options: .backwards) else { return nil }
        // Chrome can add more after the state, such as " - Memory usage - 19.5 MB".
        let rest = label[state.upperBound...]
        guard rest.isEmpty || rest.hasPrefix(" - ") else { return nil }
        let title = String(label[..<state.lowerBound])
        return title.isEmpty || isMeet(title) ? nil : title
    }

    private static func isMeet(_ title: String) -> Bool {
        title.prefix { $0.isLetter || $0.isNumber } == meetTitle
    }
}
