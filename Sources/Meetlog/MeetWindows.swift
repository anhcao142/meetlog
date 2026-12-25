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
        let tileRoots: [AXUIElement]
        let nextWalk: ContinuousClock.Instant
    }

    private let isStopped: () -> Bool
    private var wasPageTreeOpen: [AXUIElement: Bool] = [:]
    private var pages: [AXUIElement: Page] = [:]

    init(isStopped: @escaping () -> Bool) {
        self.isStopped = isStopped
    }

    var hasFoundMeet: Bool { !wasPageTreeOpen.isEmpty }

    func visibleElements() throws -> [PageElement]? {
        let windows = try callWindows()
        let listedWindows = windows.isEmpty ? [] : Self.listedWindows()
        let visibleWindows = windows.filter { window in
            ListedWindow.isVisible(
                processID: window.processID, frame: window.frame, isMain: window.isMain, among: listedWindows)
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
        var callWindows: [Window] = []
        for process in NSRunningApplication.runningApplications(withBundleIdentifier: Self.chromeID) {
            let app = AXUIElementCreateApplication(process.processIdentifier)
            let windows = try app.values(of: [kAXWindowsAttribute])[kAXWindowsAttribute] as? [AXUIElement] ?? []
            for window in windows {
                let names = [kAXDocumentAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXMainAttribute]
                guard let values = try window.valuesIfPresent(of: names) else { continue }
                guard try isInCall(app, document: values[kAXDocumentAttribute] as? String) else { continue }
                guard let frame = AXUIElement.frame(in: values) else { continue }
                callWindows.append(
                    Window(
                        element: window,
                        processID: process.processIdentifier,
                        frame: frame,
                        isMain: values[kAXMainAttribute] as? Bool ?? false))
            }
        }
        return callWindows
    }

    private func isInCall(_ app: AXUIElement, document: String?) throws -> Bool {
        let url = document.flatMap { URL(string: $0) }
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
        guard !webAreas.isEmpty else { return nil }
        var tileRoots: [AXUIElement] = []
        let elements = try webAreas.compactMap { try pageElement($0, tileRoots: &tileRoots) }
        pages[window] = Page(tileRoots: tileRoots, nextWalk: .now + Self.walkInterval)
        return elements
    }

    private func knownTiles(of page: Page) throws -> [PageElement]? {
        var tileRoots: [AXUIElement] = []
        let tiles = try page.tileRoots.compactMap { try pageElement($0, tileRoots: &tileRoots) }
        return tileRoots == page.tileRoots ? tiles : nil
    }

    private func webAreas(in element: AXUIElement) throws -> [AXUIElement] {
        if isStopped() { throw CancellationError() }
        let names = [kAXRoleAttribute, kAXURLAttribute, kAXChildrenAttribute]
        guard let values = try element.valuesIfPresent(of: names) else { return [] }
        if values[kAXRoleAttribute] as? String == Self.webAreaRole {
            return Self.isCallPage(values) ? [element] : []
        }
        let children = values[kAXChildrenAttribute] as? [AXUIElement] ?? []
        return try children.flatMap(webAreas)
    }

    private func pageElement(_ element: AXUIElement, tileRoots: inout [AXUIElement]) throws -> PageElement? {
        if isStopped() { throw CancellationError() }
        let names = [
            kAXRoleAttribute, kAXURLAttribute, kAXValueAttribute, Self.classesAttribute, kAXChildrenAttribute,
        ]
        guard let values = try element.valuesIfPresent(of: names) else { return nil }
        let role = values[kAXRoleAttribute] as? String ?? ""
        if role == Self.webAreaRole, !Self.isCallPage(values) { return nil }

        let classes = Set(values[Self.classesAttribute] as? [String] ?? [])
        var children: [PageElement] = []
        if !classes.contains(MeetPage.buttonsClass) {
            for child in values[kAXChildrenAttribute] as? [AXUIElement] ?? [] {
                guard let childElement = try pageElement(child, tileRoots: &tileRoots) else { continue }
                children.append(childElement)
            }
        }
        let pageElement = PageElement(
            role: role, value: values[kAXValueAttribute] as? String, classes: classes, children: children)
        if pageElement.isTileRoot {
            tileRoots.append(element)
        }
        return pageElement
    }

    private static func isCallPage(_ values: [String: CFTypeRef]) -> Bool {
        let url = values[kAXURLAttribute] as? URL
        return MeetPage.isMeet(url) || MeetPage.isBlank(url)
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
