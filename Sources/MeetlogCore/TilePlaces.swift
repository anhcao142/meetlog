public struct TilePlaces<Element: Equatable> {
    private struct Place {
        let roots: [Element]
        let parent: Element
        let children: [Element]
    }

    private var places: [Place] = []

    public init() {}

    public var isEmpty: Bool { places.isEmpty }

    public var roots: [Element] { places.flatMap(\.roots) }

    public mutating func add(roots: [Element], parent: Element, children: [Element]) {
        places.append(Place(roots: roots, parent: parent, children: children))
    }

    public func areCurrent(children: (Element) throws -> [Element]?) rethrows -> Bool {
        try places.allSatisfy { try children($0.parent) == $0.children }
    }
}
