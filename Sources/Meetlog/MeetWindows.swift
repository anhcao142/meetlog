import AppKit
import ApplicationServices
import MeetlogCore

final class MeetWindows {
    static let chromeID = "com.google.Chrome"
    private static let pageTreeAttribute = "AXEnhancedUserInterface"
    private static let classesAttribute = "AXDOMClassList"
    private static let webAreaRole = "AXWebArea"
    private static let walkInterval: Duration = .seconds(5)

    private struct Window {
        let element: AXUIElement
        let processID: pid_t
        let frame: CGRect
        let isMain: Bool
    }

    private struct Page {
        let tilePlaces: TilePlaces<AXUIElement>
        let nextWalk: ContinuousClock.Instant
    }

    private let isStopped: () -> Bool
    private var wasPageTreeOpen: [AXUIElement: Bool] = [:]
    private var pages: [AXUIElement: Page] = [:]
    private var meetCodes: Set<String> = []

    init(isStopped: @escaping () -> Bool) {
        self.isStopped = isStopped
    }

    var hasFoundMeet: Bool { !wasPageTreeOpen.isEmpty }

    var meetCode: String? { meetCodes.count == 1 ? meetCodes.first : nil }

    func visibleElements() throws -> [PageElement]? {
        let windows = try callWindows()
        let listedWindows = windows.isEmpty ? [] : Self.listedWindows()
        let displays = windows.isEmpty ? [] : Self.displays()
        let visibleWindows = windows.filter { window in
            ListedWindow.isVisible(
                processID: window.processID,
                frame: window.frame,
                isMain: window.isMain,
                among: listedWindows,
                displays: displays)
        }
        let visibleIDs = Set(visibleWindows.map(\.element))
        pages = pages.filter { visibleIDs.contains($0.key) }
        let elementsByWindow = try visibleWindows.compactMap { try elements(in: $0.element) }
        return elementsByWindow.isEmpty ? nil : elementsByWindow.flatMap(\.self)
    }

    func closePageTrees() {
        for (app, wasOpen) in wasPageTreeOpen where !wasOpen {
            AXUIElementSetAttributeValue(app, Self.pageTreeAttribute as CFString, kCFBooleanFalse)
        }
        wasPageTreeOpen = [:]
    }

    private func callWindows() throws -> [Window] {
        meetCodes = []
        var openCodes: Set<String> = []
        var callWindows: [Window] = []
        for process in NSRunningApplication.runningApplications(withBundleIdentifier: Self.chromeID) {
            try checkNotStopped()
            let app = AXUIElementCreateApplication(process.processIdentifier)
            let windows = try app.values(of: [kAXWindowsAttribute])[kAXWindowsAttribute] as? [AXUIElement] ?? []
            for window in windows {
                try checkNotStopped()
                let names = [kAXDocumentAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXMainAttribute]
                guard let values = try window.valuesIfPresent(of: names) else { continue }
                let url = (values[kAXDocumentAttribute] as? String).flatMap { URL(string: $0) }
                if let code = MeetPage.code(in: url) {
                    openCodes.insert(code)
                }
                guard try isInCall(app, url: url) else { continue }
                guard let frame = AXUIElement.frame(in: values) else { continue }
                callWindows.append(
                    Window(
                        element: window,
                        processID: process.processIdentifier,
                        frame: frame,
                        isMain: values[kAXMainAttribute] as? Bool ?? false))
            }
        }
        meetCodes = openCodes
        return callWindows
    }

    private func isInCall(_ app: AXUIElement, url: URL?) throws -> Bool {
        if MeetPage.isMeet(url) {
            try openPageTree(of: app)
            return true
        }
        // The picture in picture window of a call is a blank page.
        return MeetPage.isBlank(url) && wasPageTreeOpen[app] != nil
    }

    private func openPageTree(of app: AXUIElement) throws {
        guard wasPageTreeOpen[app] == nil else { return }
        let wasOpen = try app.values(of: [Self.pageTreeAttribute])[Self.pageTreeAttribute] as? Bool ?? false
        try checkNotStopped()
        wasPageTreeOpen[app] = wasOpen
        if !wasOpen {
            // Chrome answers with an error here and opens the page tree anyway.
            AXUIElementSetAttributeValue(app, Self.pageTreeAttribute as CFString, kCFBooleanTrue)
        }
    }

    private func elements(in window: AXUIElement) throws -> [PageElement]? {
        if let page = pages[window], page.nextWalk > .now, let tiles = try knownTiles(of: page) {
            return tiles
        }
        pages[window] = nil
        let webAreas = try webAreas(in: window)
        var tilePlaces = TilePlaces<AXUIElement>()
        let elements = try webAreas.compactMap { try pageElement($0, tilePlaces: &tilePlaces) }
        guard !tilePlaces.isEmpty else { return nil }
        pages[window] = Page(tilePlaces: tilePlaces, nextWalk: .now + Self.walkInterval)
        return elements
    }

    private func knownTiles(of page: Page) throws -> [PageElement]? {
        guard try page.tilePlaces.areCurrent(children: children) else { return nil }
        var tiles: [PageElement] = []
        var nestedPlaces = TilePlaces<AXUIElement>()
        for root in page.tilePlaces.roots {
            guard let tile = try pageElement(root, tilePlaces: &nestedPlaces), tile.isTileRoot else { return nil }
            tiles.append(tile)
        }
        return tiles
    }

    private func children(of element: AXUIElement) throws -> [AXUIElement]? {
        try checkNotStopped()
        return try element.valuesIfPresent(of: [kAXChildrenAttribute])?[kAXChildrenAttribute] as? [AXUIElement]
    }

    private func checkNotStopped() throws {
        if isStopped() { throw CancellationError() }
    }

    private func webAreas(in element: AXUIElement) throws -> [AXUIElement] {
        try checkNotStopped()
        let names = [kAXRoleAttribute, kAXURLAttribute, kAXChildrenAttribute]
        guard let values = try element.valuesIfPresent(of: names) else { return [] }
        if values[kAXRoleAttribute] as? String == Self.webAreaRole {
            return Self.isCallPage(values) ? [element] : []
        }
        let children = values[kAXChildrenAttribute] as? [AXUIElement] ?? []
        return try children.flatMap(webAreas)
    }

    private func pageElement(
        _ element: AXUIElement, tilePlaces: inout TilePlaces<AXUIElement>
    ) throws -> PageElement? {
        try checkNotStopped()
        let names = [
            kAXRoleAttribute, kAXURLAttribute, kAXValueAttribute, Self.classesAttribute, kAXChildrenAttribute,
        ]
        guard let values = try element.valuesIfPresent(of: names) else { return nil }
        let role = values[kAXRoleAttribute] as? String ?? ""
        if role == Self.webAreaRole, !Self.isCallPage(values) { return nil }

        let classes = Set(values[Self.classesAttribute] as? [String] ?? [])
        var children: [PageElement] = []
        if !classes.contains(MeetPage.buttonsClass) {
            let childElements = values[kAXChildrenAttribute] as? [AXUIElement] ?? []
            var tileRoots: [AXUIElement] = []
            for childElement in childElements {
                guard let child = try pageElement(childElement, tilePlaces: &tilePlaces) else { continue }
                children.append(child)
                if child.isTileRoot {
                    tileRoots.append(childElement)
                }
            }
            if !tileRoots.isEmpty {
                tilePlaces.add(roots: tileRoots, parent: element, children: childElements)
            }
        }
        return PageElement(
            role: role, value: values[kAXValueAttribute] as? String, classes: classes, children: children)
    }

    private static func isCallPage(_ values: [String: CFTypeRef]) -> Bool {
        let url = values[kAXURLAttribute] as? URL
        return MeetPage.isMeet(url) || MeetPage.isBlank(url)
    }

    // The window list counts from the top left like these frames, and NSScreen counts from the bottom left.
    private static func displays() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success else { return [] }
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displayIDs, &count) == .success else { return [] }
        return displayIDs.prefix(Int(count)).map(CGDisplayBounds)
    }

    private static func listedWindows() -> [ListedWindow] {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.compactMap { window in
            guard
                let processID = window[kCGWindowOwnerPID] as? pid_t,
                let bounds = window[kCGWindowBounds] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds),
                let layer = window[kCGWindowLayer] as? Int,
                let alpha = window[kCGWindowAlpha] as? Double
            else { return nil }
            return ListedWindow(processID: processID, frame: frame, layer: layer, alpha: alpha)
        }
    }
}
