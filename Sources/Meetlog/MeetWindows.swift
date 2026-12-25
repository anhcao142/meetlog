import AppKit
import ApplicationServices
import MeetlogCore

final class MeetWindows {
    static let chromeID = "com.google.Chrome"
    private static let pageTreeAttribute = "AXEnhancedUserInterface"
    private static let classesAttribute = "AXDOMClassList"
    private static let webAreaRole = "AXWebArea"
    private static let tabSubrole = "AXTabButton"
    private static let walkInterval: Duration = .seconds(5)

    private struct Window {
        let element: AXUIElement
        let processID: pid_t
        let frame: CGRect
        let isMain: Bool
    }

    private struct Page {
        let tilePlaces: ElementPlaces<AXUIElement>
        let microphoneButton: AXUIElement?
        let nextWalk: ContinuousClock.Instant
    }

    private struct TabStrip {
        let tabPlaces: ElementPlaces<AXUIElement>
        let nextWalk: ContinuousClock.Instant
    }

    private struct Walk {
        var tilePlaces = ElementPlaces<AXUIElement>()
        var microphone: Microphone?
        var skippedElements: [AXUIElement] = []
    }

    private struct Microphone {
        let button: AXUIElement
        let isMuted: Bool
    }

    private struct WindowReading {
        let elements: [PageElement]?
        let isMuted: Bool?
    }

    private let isStopped: () -> Bool
    private var wasPageTreeOpen: [AXUIElement: Bool] = [:]
    private var pages: [AXUIElement: Page] = [:]
    private var chromeWindows: [AXUIElement] = []
    private var tabStrips: [AXUIElement: TabStrip] = [:]
    private var meetCodes: Set<String> = []
    private(set) var mutedWindows: [Bool] = []

    init(isStopped: @escaping () -> Bool) {
        self.isStopped = isStopped
    }

    var hasFoundMeet: Bool { !wasPageTreeOpen.isEmpty }

    var meetCode: String? { meetCodes.count == 1 ? meetCodes.first : nil }

    func visibleElements() throws -> [PageElement]? {
        mutedWindows = []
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
        let readings = try visibleWindows.map { try read($0.element) }
        mutedWindows = readings.compactMap(\.isMuted)
        let elementsByWindow = readings.compactMap(\.elements)
        return elementsByWindow.isEmpty ? nil : elementsByWindow.flatMap(\.self)
    }

    func soundTabTitle() throws -> String? {
        tabStrips = tabStrips.filter { chromeWindows.contains($0.key) }
        for window in chromeWindows {
            for tab in try tabPlaces(in: window).elements {
                try checkNotStopped()
                let values = try tab.valuesIfPresent(of: [kAXDescriptionAttribute, kAXTitleAttribute]) ?? [:]
                if let title = ChromeTab.soundTitle(label: Self.label(in: values)) { return title }
            }
        }
        return nil
    }

    func closePageTrees() {
        for (app, wasOpen) in wasPageTreeOpen where !wasOpen {
            AXUIElementSetAttributeValue(app, Self.pageTreeAttribute as CFString, kCFBooleanFalse)
        }
        wasPageTreeOpen = [:]
    }

    private func callWindows() throws -> [Window] {
        meetCodes = []
        chromeWindows = []
        var openWindows: [AXUIElement] = []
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
            if wasPageTreeOpen[app] != nil {
                openWindows += windows
            }
        }
        chromeWindows = openWindows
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

    private func read(_ window: AXUIElement) throws -> WindowReading {
        if let page = pages[window], page.nextWalk > .now, let reading = try read(page) {
            return reading
        }
        pages[window] = nil
        let webAreas = try webAreas(in: window)
        var walk = Walk()
        let elements = try webAreas.compactMap { try pageElement($0, walk: &walk) }
        let microphone = try walk.microphone ?? microphone(below: walk.skippedElements)
        guard !walk.tilePlaces.isEmpty else { return WindowReading(elements: nil, isMuted: microphone?.isMuted) }
        pages[window] = Page(
            tilePlaces: walk.tilePlaces, microphoneButton: microphone?.button, nextWalk: .now + Self.walkInterval)
        return WindowReading(elements: elements, isMuted: microphone?.isMuted)
    }

    private func read(_ page: Page) throws -> WindowReading? {
        let isMuted = try page.microphoneButton.flatMap(isMuted)
        let isButtonGone = page.microphoneButton != nil && isMuted == nil
        guard !isButtonGone, let tiles = try knownTiles(of: page) else { return nil }
        return WindowReading(elements: tiles, isMuted: isMuted)
    }

    private func isMuted(by button: AXUIElement) throws -> Bool? {
        try checkNotStopped()
        let names = [kAXRoleAttribute, kAXDescriptionAttribute, kAXTitleAttribute]
        return try button.valuesIfPresent(of: names).flatMap(Self.isMuted)
    }

    private func microphone(below elements: [AXUIElement]) throws -> Microphone? {
        for element in elements {
            let children = try children(of: element) ?? []
            for child in children {
                if let isMuted = try isMuted(by: child) { return Microphone(button: child, isMuted: isMuted) }
            }
            if let microphone = try microphone(below: children) { return microphone }
        }
        return nil
    }

    private func tabPlaces(in window: AXUIElement) throws -> ElementPlaces<AXUIElement> {
        if let strip = tabStrips[window], strip.nextWalk > .now,
            try strip.tabPlaces.areCurrent(children: children)
        {
            return strip.tabPlaces
        }
        var tabPlaces = ElementPlaces<AXUIElement>()
        try addTabs(below: window, to: &tabPlaces)
        tabStrips[window] = TabStrip(tabPlaces: tabPlaces, nextWalk: .now + Self.walkInterval)
        return tabPlaces
    }

    private func addTabs(below element: AXUIElement, to tabPlaces: inout ElementPlaces<AXUIElement>) throws {
        let children = try children(of: element) ?? []
        var tabs: [AXUIElement] = []
        for child in children {
            guard let values = try child.valuesIfPresent(of: [kAXRoleAttribute, kAXSubroleAttribute]) else { continue }
            if values[kAXSubroleAttribute] as? String == Self.tabSubrole {
                tabs.append(child)
            } else if values[kAXRoleAttribute] as? String != Self.webAreaRole {
                try addTabs(below: child, to: &tabPlaces)
            }
        }
        if !tabs.isEmpty {
            tabPlaces.add(tabs, parent: element, children: children)
        }
    }

    private func knownTiles(of page: Page) throws -> [PageElement]? {
        guard try page.tilePlaces.areCurrent(children: children) else { return nil }
        var tiles: [PageElement] = []
        var tileWalk = Walk()
        for root in page.tilePlaces.elements {
            guard let tile = try pageElement(root, walk: &tileWalk), tile.isTileRoot else { return nil }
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

    private func pageElement(_ element: AXUIElement, walk: inout Walk) throws -> PageElement? {
        try checkNotStopped()
        let names = [
            kAXRoleAttribute, kAXURLAttribute, kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute,
            Self.classesAttribute, kAXChildrenAttribute,
        ]
        guard let values = try element.valuesIfPresent(of: names) else { return nil }
        let role = values[kAXRoleAttribute] as? String ?? ""
        if role == Self.webAreaRole, !Self.isCallPage(values) { return nil }
        if let isMuted = Self.isMuted(in: values) {
            walk.microphone = Microphone(button: element, isMuted: isMuted)
        }

        let classes = Set(values[Self.classesAttribute] as? [String] ?? [])
        var children: [PageElement] = []
        if classes.contains(MeetPage.buttonsClass) {
            walk.skippedElements.append(element)
        } else {
            let childElements = values[kAXChildrenAttribute] as? [AXUIElement] ?? []
            var tileRoots: [AXUIElement] = []
            for childElement in childElements {
                guard let child = try pageElement(childElement, walk: &walk) else { continue }
                children.append(child)
                if child.isTileRoot {
                    tileRoots.append(childElement)
                }
            }
            if !tileRoots.isEmpty {
                walk.tilePlaces.add(tileRoots, parent: element, children: childElements)
            }
        }
        return PageElement(
            role: role, value: values[kAXValueAttribute] as? String, classes: classes, children: children)
    }

    private static func isMuted(in values: [String: CFTypeRef]) -> Bool? {
        guard values[kAXRoleAttribute] as? String == kAXButtonRole else { return nil }
        return MeetPage.isMuted(microphoneLabel: label(in: values))
    }

    private static func label(in values: [String: CFTypeRef]) -> String {
        let labels = [kAXDescriptionAttribute, kAXTitleAttribute].compactMap { values[$0] as? String }
        return labels.first { !$0.isEmpty } ?? ""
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
