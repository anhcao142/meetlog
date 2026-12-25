import Foundation

public enum MeetPage {
    private static let host = "meet.google.com"
    // Google can rename these classes with any release of Meet.
    public static let buttonsClass = "tTdl5d"
    static let tileClass = "oZRSLe"
    static let ownTileClass = "eQJ1qd"
    static let lastSpeakerClass = "kssMZb"
    static let meterClasses: Set<String> = ["DYfzY", "cYKTje"]
    static let soundClasses: Set<String> = ["HX2H7", "OgVli", "wEsLMd", "Oaajhc"]
    static let ownRowText = "(You)"
    private static let microphoneLabels = ["Turn on microphone": true, "Turn off microphone": false]

    public static func isMeet(_ url: URL?) -> Bool {
        url?.host() == host
    }

    public static func code(in url: URL?) -> String? {
        guard let url, isMeet(url), let firstPart = url.pathComponents.dropFirst().first else { return nil }
        return codes(in: "\(host)/\(firstPart)").first
    }

    static func codes(in text: String) -> Set<String> {
        let link = /meet\.google\.com\/([a-z]{3}-[a-z]{4}-[a-z]{3})(?![\w-])/.ignoresCase()
        return Set(text.matches(of: link).map { $0.1.lowercased() })
    }

    public static func isMuted(microphoneLabel label: String) -> Bool? {
        microphoneLabels.first { label == $0.key || label.hasPrefix("\($0.key) (") }?.value
    }

    public static func isMuted(in windows: [Bool], before wasMuted: Bool?) -> Bool? {
        windows.isEmpty ? wasMuted : windows.allSatisfy(\.self)
    }

    public static func isBlank(_ url: URL?) -> Bool {
        url?.absoluteString == "about:blank"
    }
}

public struct PageElement: Sendable {
    let role: String
    let value: String?
    let classes: Set<String>
    let children: [PageElement]

    public init(role: String, value: String?, classes: Set<String>, children: [PageElement]) {
        self.role = role
        self.value = value
        self.classes = classes
        self.children = children
    }

    public var isTileRoot: Bool {
        children.contains { $0.classes.contains(MeetPage.tileClass) }
    }

    public var tiles: [MeetTile] {
        subtree.filter(\.isTileRoot).map(MeetTile.init(root:))
    }

    public var ownNames: Set<String> {
        var names: Set<String> = []
        for element in subtree {
            let texts = element.children.compactMap(\.text)
            guard texts.contains(MeetPage.ownRowText) else { continue }
            if let name = texts.first(where: { $0 != MeetPage.ownRowText }) {
                names.insert(name)
            }
        }
        return names
    }

    fileprivate var subtree: [PageElement] {
        [self] + children.flatMap(\.subtree)
    }

    // People choose their own names, and a line break in one could pass for another line of the transcript.
    fileprivate var text: String? {
        guard role == "AXStaticText", let value else { return nil }
        let text = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.isEmpty ? nil : text
    }
}

public struct MeetTile: Sendable {
    public enum Meter: Sendable {
        case none
        case silent
        case sound
    }

    public let name: String?
    public let isOwn: Bool
    public let meter: Meter
    public let isLastSpeaker: Bool

    public init(name: String?, isOwn: Bool, meter: Meter, isLastSpeaker: Bool) {
        self.name = name
        self.isOwn = isOwn
        self.meter = meter
        self.isLastSpeaker = isLastSpeaker
    }

    fileprivate init(root: PageElement) {
        let elements = root.subtree
        name = elements.lazy.compactMap(\.text).first
        isOwn = root.classes.contains(MeetPage.ownTileClass)
        meter = Self.meter(in: elements)
        isLastSpeaker = elements.contains { $0.classes.contains(MeetPage.lastSpeakerClass) }
    }

    private static func meter(in elements: [PageElement]) -> Meter {
        guard let meter = elements.first(where: { $0.classes.isSuperset(of: MeetPage.meterClasses) }) else {
            return .none
        }
        return meter.classes.isDisjoint(with: MeetPage.soundClasses) ? .silent : .sound
    }
}
