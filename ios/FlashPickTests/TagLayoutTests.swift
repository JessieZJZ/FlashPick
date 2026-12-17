import XCTest
@testable import FlashPick

/// Same cases as Android `TagLayoutTest`.
final class TagLayoutTests: XCTestCase {

    private let metrics = TagLayoutMetrics(containerSize: CGSize(width: 1000, height: 1000))
    private var ids: [String: UUID] = [:]

    private func id(_ name: String) -> UUID {
        if let existing = ids[name] { return existing }
        let new = UUID()
        ids[name] = new
        return new
    }

    private func item(_ name: String, _ left: CGFloat, _ top: CGFloat, size: CGFloat = 100, width: CGFloat = 200) -> TagLayoutItem {
        TagLayoutItem(id: id(name), box: CGRect(x: left, y: top, width: size, height: size), fullWidth: width, compactWidth: 34)
    }

    /// Runs the layout frame by frame, feeding each frame's result into the next.
    private final class Session {
        let metrics: TagLayoutMetrics
        var previous: [UUID: TagPlacement] = [:]
        init(_ metrics: TagLayoutMetrics) { self.metrics = metrics }
        func frame(_ items: [TagLayoutItem], focused: UUID? = nil, dragging: UUID? = nil) -> [UUID: TagPlacement] {
            previous = layoutCandidateTags(items: items, focusedId: focused, draggingId: dragging, previous: previous, metrics: metrics)
            return previous
        }
    }

    /// Four boxes piled up: tags go above, below, inside, then a "#n" badge.
    private var pile: [TagLayoutItem] {
        [item("1", 100, 200), item("2", 150, 200), item("3", 120, 210), item("4", 110, 205)]
    }

    func testSeparateBoxesGetFullTagsAbove() {
        let result = Session(metrics).frame([item("1", 100, 200), item("2", 500, 200)])
        XCTAssertEqual(result[id("1")]?.slot, .above)
        XCTAssertEqual(result[id("2")]?.slot, .above)
        XCTAssertFalse(result.values.contains { $0.compact })
    }

    func testCrowdedNeighboursMoveBelowThenInsideThenShrink() {
        let result = Session(metrics).frame(pile)
        XCTAssertEqual(result[id("1")]?.slot, .above)
        XCTAssertEqual(result[id("2")]?.slot, .below)
        XCTAssertEqual(result[id("3")]?.slot, .inside)
        XCTAssertEqual(result[id("4")]?.compact, true)
    }

    func testDraggingABoxAcrossOthersLeavesTheirTagsUntouched() {
        let session = Session(metrics)
        let still = [item("1", 100, 200), item("2", 400, 200), item("3", 700, 200),
                     item("4", 100, 500), item("5", 400, 500), item("6", 700, 500)]
        let before = session.frame(still + [item("7", 100, 800)])
        _ = session.frame(still + [item("7", 100, 800)], focused: id("7"))
        for y in stride(from: CGFloat(800), through: 150, by: -25) {
            for x in stride(from: CGFloat(50), through: 750, by: 25) {
                let frame = session.frame(still + [item("7", x, y)], focused: id("7"), dragging: id("7"))
                for s in still {
                    XCTAssertEqual(frame[s.id], before[s.id], "tag moved while dragging #7 to (\(x),\(y))")
                }
                XCTAssertEqual(frame[id("7")]?.compact, false)
            }
        }
    }

    func testDraggedTagKeepsItsSideInsteadOfFlipping() {
        let session = Session(metrics)
        let other = item("1", 300, 300)
        _ = session.frame([other, item("2", 300, 700)], focused: id("2"))
        for y in stride(from: CGFloat(700), to: 100, by: -10) {
            let frame = session.frame([other, item("2", 300, y)], focused: id("2"), dragging: id("2"))
            XCTAssertEqual(frame[id("2")]?.slot, .above)
        }
    }

    func testDroppingOnTopOfAnotherTagKeepsTheOtherTagFull() {
        let session = Session(metrics)
        let a = item("1", 300, 300)
        _ = session.frame([a, item("2", 300, 700)], focused: id("2"))
        let dropped = item("2", 320, 310)
        _ = session.frame([a, dropped], focused: id("2"), dragging: id("2"))
        let afterDrop = session.frame([a, dropped], focused: id("2"))
        XCTAssertEqual(afterDrop[id("1")]?.slot, .above)
        XCTAssertEqual(afterDrop[id("1")]?.compact, false)
        XCTAssertEqual(afterDrop[id("2")]?.compact, false)

        let unfocused = session.frame([a, dropped])
        XCTAssertEqual(unfocused[id("1")], afterDrop[id("1")])
        XCTAssertEqual(unfocused[id("2")]?.overlapsOthers, false)
    }

    func testFocusingACompactTagExpandsItWithoutMovingNeighbours() {
        let session = Session(metrics)
        let before = session.frame(pile)
        XCTAssertEqual(before[id("4")]?.compact, true)
        let focused = session.frame(pile, focused: id("4"))
        XCTAssertEqual(focused[id("4")]?.compact, false)
        for name in ["1", "2", "3"] { XCTAssertEqual(focused[id(name)], before[id(name)]) }
    }

    func testTagSpaceFreedByDeletionIsReused() {
        let session = Session(metrics)
        XCTAssertEqual(session.frame(pile)[id("4")]?.compact, true)
        let after = session.frame(pile.filter { $0.id != id("3") })
        XCTAssertEqual(after[id("4")]?.compact, false)
    }
}
