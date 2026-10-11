import XCTest

/// Il menu laterale deve accettare i tocchi sulle sue voci: un riscontro dei
/// tester diceva che l'oscuramento era fuori posto e le voci non rispondevano.
final class SideMenuTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment = [
            "YGMUSIC_SERVER": env["YGMUSIC_SERVER"] ?? "",
            "YGMUSIC_USER": env["YGMUSIC_USER"] ?? "",
            "YGMUSIC_PASSWORD": env["YGMUSIC_PASSWORD"] ?? "",
            "YGMUSIC_UI": "menu",
        ]
        app.launch()
    }

    func testMenuItemOpensSettings() {
        let row = app.buttons["menu.settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), "La voce del menu non c'è")
        row.tap()

        let disconnect = app.buttons.matching(
            NSPredicate(format: "label IN %@", ["Disconnetti", "Log out"])
        ).firstMatch
        XCTAssertTrue(disconnect.waitForExistence(timeout: 5), "Toccare la voce non ha aperto le impostazioni")
    }

    func testTapOutsideClosesMenu() {
        let row = app.buttons["menu.settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()

        // Il pannello resta nell'albero anche da chiuso, spostato fuori schermo.
        let gone = NSPredicate(format: "isHittable == false")
        let wait = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: row)], timeout: 4)
        XCTAssertEqual(wait, .completed, "Il tocco fuori dal menu non lo ha chiuso")
    }
}
