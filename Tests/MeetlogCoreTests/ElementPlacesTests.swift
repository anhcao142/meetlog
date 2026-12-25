import MeetlogCore
import Testing

@Suite struct ElementPlacesTests {
    private let children = ["stage": ["anna", "sidebar"], "sidebar": ["own", "frame"]]

    private func places() -> ElementPlaces<String> {
        var places = ElementPlaces<String>()
        places.add(["own"], parent: "sidebar", children: ["own", "frame"])
        places.add(["anna"], parent: "stage", children: ["anna", "sidebar"])
        return places
    }

    @Test func isEmptyWithoutElements() {
        #expect(ElementPlaces<String>().isEmpty)
        #expect(!places().isEmpty)
    }

    @Test func keepsTheElementsOfEveryParent() {
        #expect(places().elements == ["own", "anna"])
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
