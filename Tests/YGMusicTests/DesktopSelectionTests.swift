import XCTest
@testable import YGMusic

/// Le regole della selezione sul Mac, come `selection.test.ts` della webapp.
final class DesktopSelectionTests: XCTestCase {

    func testPick() {
        let one = DesktopSelection.pick([], anchor: -1, row: 2, shift: false, command: false)
        XCTAssertEqual(one.rows, [2])
        XCTAssertEqual(one.anchor, 2)
        XCTAssertEqual(DesktopSelection.pick([2], anchor: 2, row: 5, shift: true, command: false).rows, [2, 3, 4, 5])
        XCTAssertEqual(DesktopSelection.pick([4], anchor: 4, row: 1, shift: true, command: false).rows, [1, 2, 3, 4])
        XCTAssertEqual(DesktopSelection.pick([2], anchor: 2, row: 5, shift: false, command: true).rows, [2, 5])
        XCTAssertEqual(DesktopSelection.pick([2, 5], anchor: 5, row: 2, shift: false, command: true).rows, [5])
        // ⇧ senza un clic prima vale come un clic
        XCTAssertEqual(DesktopSelection.pick([], anchor: -1, row: 3, shift: true, command: false).rows, [3])
    }

    func testMoveMany() {
        let list = ["a", "b", "c", "d", "e"]
        XCTAssertEqual(DesktopSelection.moveMany(list, at: [0], to: 3), ["b", "c", "a", "d", "e"])
        XCTAssertEqual(DesktopSelection.moveMany(list, at: [3, 1], to: 0), ["b", "d", "a", "c", "e"])
        XCTAssertEqual(DesktopSelection.moveMany(list, at: [0, 1], to: 5), ["c", "d", "e", "a", "b"])
        XCTAssertEqual(DesktopSelection.moveMany(list, at: [2], to: 2), list)
        XCTAssertEqual(DesktopSelection.moveMany(list, at: [2], to: 3), list)
    }
}
