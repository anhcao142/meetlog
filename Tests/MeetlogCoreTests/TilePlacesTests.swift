import MeetlogCore
import Testing

@Suite struct TilePlacesTests {
    private let children = ["stage": ["anna", "sidebar"], "sidebar": ["own", "frame"]]

    private func places() -> TilePlaces<String> {
        var places = TilePlaces<String>()
        places.add(roots: ["own"], parent: "sidebar", children: ["own", "frame"])
        places.add(roots: ["anna"], parent: "stage", children: ["anna", "sidebar"])
        return places
    }

    @Test func pageWithoutTilesIsEmpty() {
        #expect(TilePlaces<String>().isEmpty)
        #expect(!places().isEmpty)
    }

    @Test func keepsTheRootsOfEveryParent() {
        #expect(places().roots == ["own", "anna"])
    }

    @Test func sameChildrenAreCurrent() {
        #expect(places().areCurrent { children[$0] })
    }

    @Test(arguments: [
        ["stage": ["anna", "ben", "sidebar"]],
        ["stage": ["sidebar"]],
        ["stage": ["ben", "sidebar"]],
        ["sidebar": ["own", "ben", "frame"]],
    ])
    func otherChildrenAreNotCurrent(changes: [String: [String]]) {
        let changedChildren = children.merging(changes) { _, changed in changed }
        #expect(!places().areCurrent { changedChildren[$0] })
    }

    @Test func missingParentIsNotCurrent() {
        #expect(!places().areCurrent { $0 == "stage" ? children[$0] : nil })
    }

    @Test func readsEachParentOnce() {
        var readParents: [String] = []
        _ = places().areCurrent { parent in
            readParents.append(parent)
            return children[parent]
        }
        #expect(readParents == ["sidebar", "stage"])
    }
}
