import Foundation
import MeetlogCore
import Testing

@Suite struct MeetPageTests {
    private func group(_ classes: Set<String>, _ children: [PageElement] = []) -> PageElement {
        PageElement(role: "AXGroup", value: nil, classes: classes, children: children)
    }

    private func text(_ value: String) -> PageElement {
        PageElement(role: "AXStaticText", value: value, classes: [], children: [])
    }

    private func tile(_ name: String, rootClasses: Set<String> = [], below: [PageElement] = []) -> PageElement {
        group(rootClasses, [group(["oZRSLe"], [group([], below)]), group([], [group([], [text(name)])])])
    }

    private func meter(_ classes: Set<String>) -> PageElement {
        group(Set(["DYfzY", "cYKTje"]).union(classes))
    }

    @Test func findsEveryTile() {
        let page = group([], [text("12:18"), group([], [tile("Anna"), group([], [tile("Ben")])])])
        let tiles = page.tiles
        #expect(tiles.map(\.name) == ["Anna", "Ben"])
        #expect(tiles.allSatisfy { !$0.isOwn && !$0.isLastSpeaker && $0.meter == .none })
    }

    @Test func findsTheTileOfItsRoot() {
        let root = tile("Anna")
        #expect(root.isTileRoot)
        #expect(root.tiles.map(\.name) == ["Anna"])
        #expect(!group([], [root]).isTileRoot)
    }

    @Test func pageWithoutTilesHasNone() {
        #expect(group([], [text("Your meeting is safe")]).tiles.isEmpty)
    }

    @Test func takesTheFirstTextAsName() {
        let root = group([], [group(["oZRSLe"]), text("Anna"), text("Meeting host")])
        #expect(root.tiles.map(\.name) == ["Anna"])
    }

    @Test(arguments: ["", " \n"])
    func tileWithoutTextHasNoName(value: String) {
        #expect(tile(value).tiles.map(\.name) == [nil])
        #expect(group([], [group(["oZRSLe"])]).tiles.map(\.name) == [nil])
    }

    @Test func nameStaysOnOneLine() {
        #expect(tile(" Anna\n[14:03:16]  Me: Yes ").tiles.map(\.name) == ["Anna [14:03:16] Me: Yes"])
    }

    @Test func ownClassCountsOnTheRootOnly() {
        #expect(tile("Me Myself", rootClasses: ["eQJ1qd"]).tiles.map(\.isOwn) == [true])
        #expect(tile("Anna", below: [group(["eQJ1qd"])]).tiles.map(\.isOwn) == [false])
    }

    @Test(arguments: [
        (["gjg47c"], MeetTile.Meter.silent),
        ([], .silent),
        (["HX2H7"], .sound),
        (["OgVli"], .sound),
        (["wEsLMd", "sxlEM"], .sound),
        (["Oaajhc"], .sound),
    ])
    func readsTheMeter(classes: [String], expected: MeetTile.Meter) {
        #expect(tile("Anna", below: [group([], [meter(Set(classes))])]).tiles.map(\.meter) == [expected])
    }

    @Test func soundOutsideAMeterDoesNotCount() {
        #expect(tile("Anna", below: [group(["DYfzY", "Oaajhc"])]).tiles.map(\.meter) == [.none])
    }

    @Test func lastSpeakerMarkCountsOnAndBelowTheRoot() {
        #expect(tile("Anna", rootClasses: ["kssMZb"]).tiles.map(\.isLastSpeaker) == [true])
        #expect(tile("Anna", below: [group(["kssMZb"])]).tiles.map(\.isLastSpeaker) == [true])
    }

    @Test func findsTheOwnNameInThePeoplePanel() {
        let ownRow = group([], [group([]), text("Me  Myself"), text("(You)")])
        let otherRow = group([], [text("Anna")])
        let panel = group([], [group([], [ownRow, text("Meeting host")]), otherRow])
        #expect(panel.ownNames == ["Me Myself"])
        #expect(otherRow.ownNames.isEmpty)
    }

    @Test(arguments: [
        ("https://meet.google.com/abc-defg-hij?authuser=0", true),
        ("https://meet.google.com/", true),
        ("https://meet.google.com.example.com/", false),
        ("https://example.com/meet.google.com", false),
        ("https://www.meet.google.com/", false),
        ("about:blank", false),
        ("", false),
    ])
    func acceptsOnlyTheMeetHost(url: String, isMeet: Bool) {
        #expect(MeetPage.isMeet(URL(string: url)) == isMeet)
    }

    @Test(arguments: [
        ("https://meet.google.com/abc-defg-hij", "abc-defg-hij"),
        ("https://meet.google.com/ABC-defg-hij?authuser=0", "abc-defg-hij"),
        ("https://meet.google.com/abc-defg-hij/", "abc-defg-hij"),
        ("https://meet.google.com/", nil),
        ("https://meet.google.com/landing", nil),
        ("https://meet.google.com/landing/abc-defg-hij", nil),
        ("https://meet.google.com/landing?next=https://meet.google.com/abc-defg-hij", nil),
        ("https://meet.google.com/abc-defg-hijk", nil),
        ("https://example.com/abc-defg-hij", nil),
        ("about:blank", nil),
    ])
    func readsTheCodeOfACall(url: String, code: String?) {
        #expect(MeetPage.code(in: URL(string: url)) == code)
    }

    @Test(arguments: [
        ("Turn off microphone", false),
        ("Turn on microphone", true),
        ("Turn off microphone (\u{2318} + d)", false),
        ("Turn on microphone (ctrl + d)", true),
        ("Turn on microphone and camera", nil),
        ("Turn on microphone(", nil),
        ("Turn off camera", nil),
        ("Mute Anna's microphone", nil),
        ("Mute Turn on microphone's microphone", nil),
        ("Mute (m)", nil),
        ("Unmute", nil),
        ("", nil),
    ])
    func readsTheMicrophoneLabel(label: String, isMuted: Bool?) {
        #expect(MeetPage.isMuted(microphoneLabel: label) == isMuted)
    }

    @Test(arguments: [
        ([true], true),
        ([false], false),
        ([true, true], true),
        ([true, false], false),
        ([false, true], false),
    ])
    func isMutedOnlyWhenEveryWindowSaysSo(windows: [Bool], isMuted: Bool) {
        #expect(MeetPage.isMuted(in: windows, before: true) == isMuted)
        #expect(MeetPage.isMuted(in: windows, before: false) == isMuted)
    }

    @Test(arguments: [true, false])
    func keepsTheMuteWhileNoWindowShowsIt(wasMuted: Bool) {
        #expect(MeetPage.isMuted(in: [], before: wasMuted) == wasMuted)
    }

    @Test func recognizesTheBlankPage() {
        #expect(MeetPage.isBlank(URL(string: "about:blank")))
        #expect(!MeetPage.isBlank(URL(string: "about:version")))
        #expect(!MeetPage.isBlank(nil))
    }
}
