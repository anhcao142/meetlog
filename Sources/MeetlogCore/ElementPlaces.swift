public struct ElementPlaces<Element: Equatable> {
    private struct Place {
        let elements: [Element]
        let parent: Element
        let children: [Element]
    }

    private var places: [Place] = []

    public init() {}

    public var isEmpty: Bool { places.isEmpty }

    public var elements: [Element] { places.flatMap(\.elements) }

    public mutating func add(_ elements: [Element], parent: Element, children: [Element]) {
        places.append(Place(elements: elements, parent: parent, children: children))
    }

    public func areCurrent(children: (Element) throws -> [Element]?) rethrows -> Bool {
        try places.allSatisfy { try children($0.parent) == $0.children }
    }
}
