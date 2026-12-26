import AppKit
import ApplicationServices
import MeetlogCore

final class CallWindows {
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
        let isMeet: Bool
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
        let microphone: Microphone?
        var hasLeftCall = false
    }

    private let app: ReadableApp
    private let isStopped: () -> Bool
    private var wasPageTreeOpen: [AXUIElement: Bool] = [:]
    private var pages: [AXUIElement: Page] = [:]
    private var chromeWindows: [AXUIElement] = []
    private var tabStrips: [AXUIElement: TabStrip] = [:]
    private var meetCodes: Set<String> = []
    private var isMeetShown = false
    private var microphones: [AXUIElement: Microphone] = [:]
    private(set) var isMuted: Bool?
    private(set) var tabLabels: [String] = []

    init(of app: ReadableApp, isStopped: @escaping () -> Bool) {
        self.app = app
        self.isStopped = isStopped
    }

    var hasFoundCall: Bool { !wasPageTreeOpen.isEmpty }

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
        var readings: [AXUIElement: WindowReading] = [:]
        for window in visibleWindows {
            readings[window.element] = try read(window)
        }
        updateMute(in: windows, readings: readings)
        let elementsByWindow = visibleWindows.compactMap { readings[$0.element]?.elements }
        return elementsByWindow.isEmpty ? nil : elementsByWindow.flatMap(\.self)
    }

    private func updateMute(in windows: [Window], readings: [AXUIElement: WindowReading]) {
        for (window, reading) in readings {
            microphones[window] = reading.microphone
        }
        var mutes: [Bool?] = []
        for window in windows {
            guard let reading = readings[window.element] else {
                mutes += unseenMutes(of: window.element, isCoveredMeet: window.isMeet)
                continue
            }
            let hasCall = window.isMeet || reading.microphone != nil
            if hasCall, !reading.hasLeftCall {
                mutes.append(reading.microphone?.isMuted)
            }
        }
        let listedElements = Set(windows.map(\.element))
        for window in microphones.keys where !listedElements.contains(window) {
            mutes += unseenMutes(of: window, isCoveredMeet: false)
        }
        let hasLeftCall = readings.values.contains(where: \.hasLeftCall)
        isMuted = ReadableApp.isMuted(in: mutes, before: hasLeftCall ? nil : isMuted)
    }

    private func unseenMutes(of window: AXUIElement, isCoveredMeet: Bool) -> [Bool?] {
        let lastMicrophone = microphones[window]
        var microphone = lastMicrophone
        if let button = lastMicrophone?.button {
            do {
                microphone = try self.microphone(of: button)
                microphones[window] = microphone
            } catch {
                microphone = nil
            }
        }
        return ReadableApp.mutes(
            ofUnseen: microphone?.isMuted, lastRead: lastMicrophone?.isMuted, isCoveredMeet: isCoveredMeet)
    }

    func readTabs() throws {
        tabLabels = []
        guard app == .chrome, isMuted == true else { return }
        tabStrips = tabStrips.filter { chromeWindows.contains($0.key) }
        var labels: [String] = []
        for window in chromeWindows {
            for tab in try tabPlaces(in: window).elements {
                try checkNotStopped()
                let values = try tab.valuesIfPresent(of: [kAXDescriptionAttribute, kAXTitleAttribute]) ?? [:]
                labels.append(Self.label(in: values))
            }
        }
        tabLabels = labels
        if !isMeetShown, ChromeTab.isMeetClosed(labels: labels) {
            isMuted = nil
            microphones = [:]
        }
    }

    func closePageTrees() {
        for (app, wasOpen) in wasPageTreeOpen where !wasOpen {
            AXUIElementSetAttributeValue(app, Self.pageTreeAttribute as CFString, kCFBooleanFalse)
        }
        wasPageTreeOpen = [:]
    }

    private func callWindows() throws -> [Window] {
        meetCodes = []
        var openWindows: [AXUIElement] = []
        var openCodes: Set<String> = []
        var callWindows: [Window] = []
        for process in NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID) {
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
                        isMain: values[kAXMainAttribute] as? Bool ?? false,
                        isMeet: MeetPage.isMeet(url)))
            }
            if wasPageTreeOpen[app] != nil {
                openWindows += windows
            }
        }
        // Windows on another desktop are missing in the list of the app, but still answer.
        openWindows += try chromeWindows.filter { try !openWindows.contains($0) && isOpen($0) }
        chromeWindows = openWindows
        isMeetShown = callWindows.contains(where: \.isMeet)
        meetCodes = openCodes
        return callWindows
    }

    private func isInCall(_ process: AXUIElement, url: URL?) throws -> Bool {
        if app == .teams || MeetPage.isMeet(url) {
            try openPageTree(of: process)
            return true
        }
        // The picture in picture window of a call is a blank page.
        return MeetPage.isBlank(url) && wasPageTreeOpen[process] != nil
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

    private func isOpen(_ window: AXUIElement) throws -> Bool {
        try checkNotStopped()
        return try window.valuesIfPresent(of: [kAXRoleAttribute]) != nil
    }

    private func read(_ window: Window) throws -> WindowReading {
        if let page = pages[window.element], !isWalkDue(page), let reading = try read(page) {
            return reading
        }
        pages[window.element] = nil
        if app == .teams { return try readTeams(window.element) }
        let webAreas = try webAreas(in: window.element)
        var walk = Walk()
        let elements = try webAreas.compactMap { try pageElement($0, walk: &walk) }
        let microphone = try walk.microphone ?? microphone(in: walk.skippedElements)
        guard !walk.tilePlaces.isEmpty else {
            let hasLeftCall = window.isMeet && MeetPage.hasLeftCall(elements, isMuted: microphone?.isMuted)
            return WindowReading(elements: nil, microphone: microphone, hasLeftCall: hasLeftCall)
        }
        pages[window.element] = Page(
            tilePlaces: walk.tilePlaces, microphoneButton: microphone?.button, nextWalk: .now + Self.walkInterval)
        return WindowReading(elements: elements, microphone: microphone)
    }

    private func readTeams(_ window: AXUIElement) throws -> WindowReading {
        let microphone = try microphone(in: [window])
        pages[window] = Page(
            tilePlaces: ElementPlaces(), microphoneButton: microphone?.button, nextWalk: .now + Self.walkInterval)
        return WindowReading(elements: nil, microphone: microphone)
    }

    private func isWalkDue(_ page: Page) -> Bool {
        if page.nextWalk <= .now { return true }
        return app.isWalkDue(hasButton: page.microphoneButton != nil, isMuted: isMuted)
    }

    private func read(_ page: Page) throws -> WindowReading? {
        var microphone: Microphone?
        if let button = page.microphoneButton {
            microphone = try self.microphone(of: button)
            guard microphone != nil else { return nil }
        }
        guard let tiles = try knownTiles(of: page) else { return nil }
        return WindowReading(elements: tiles, microphone: microphone)
    }

    private func microphone(of button: AXUIElement) throws -> Microphone? {
        try checkNotStopped()
        let names = [kAXRoleAttribute, kAXDescriptionAttribute, kAXTitleAttribute]
        guard let values = try button.valuesIfPresent(of: names), let isMuted = isMuted(in: values) else { return nil }
        return Microphone(button: button, isMuted: isMuted)
    }

    private func microphone(in elements: [AXUIElement]) throws -> Microphone? {
        let names = [kAXRoleAttribute, kAXDescriptionAttribute, kAXTitleAttribute, kAXChildrenAttribute]
        for element in elements {
            try checkNotStopped()
            guard let values = try element.valuesIfPresent(of: names) else { continue }
            if let isMuted = isMuted(in: values) { return Microphone(button: element, isMuted: isMuted) }
            let children = values[kAXChildrenAttribute] as? [AXUIElement] ?? []
            if let microphone = try microphone(in: children) { return microphone }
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
        if let isMuted = isMuted(in: values) {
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

    private func isMuted(in values: [String: CFTypeRef]) -> Bool? {
        let role = values[kAXRoleAttribute] as? String
        let isTeamsCheckBox = app == .teams && role == kAXCheckBoxRole
        guard role == kAXButtonRole || isTeamsCheckBox else { return nil }
        return app.isMuted(microphoneLabel: Self.label(in: values))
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
