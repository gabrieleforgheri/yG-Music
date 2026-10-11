import XCTest

/// La barra inferiore non deve muoversi quando la tastiera si alza.
final class KeyboardTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment = [
            "YGMUSIC_SERVER": env["YGMUSIC_SERVER"] ?? "",
            "YGMUSIC_USER": env["YGMUSIC_USER"] ?? "",
            "YGMUSIC_PASSWORD": env["YGMUSIC_PASSWORD"] ?? "",
            "YGMUSIC_TAB": "search",
        ]
        app.launch()
    }

    func testTabBarStaysPutWhenKeyboardRises() {
        let tabBar = app.otherElements["tabbar"]
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "La barra inferiore non c'è")
        let restingY = tabBar.frame.minY

        // Si apre la ricerca e si scrive: la tastiera deve alzarsi.
        let opener = app.buttons["search.open"]
        XCTAssertTrue(opener.waitForExistence(timeout: 10), "Il campo bianco di apertura non c'è")
        opener.tap()

        // Il campo può risultare al sistema come textField o searchField.
        let field = app.descendants(matching: .any)["search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Il campo di ricerca non è comparso")
        if !field.hasFocus { field.tap() }
        field.typeText("a")

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "La tastiera non si è alzata: prova non valida")

        // Fotografia dello stato con la tastiera alzata, per il controllo a occhio.
        let shot = XCUIScreen.main.screenshot()
        try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/ygmusic-keyboard.png"))

        // La barra deve stare esattamente dov'era, sotto la tastiera.
        let raisedY = tabBar.frame.minY
        XCTAssertEqual(
            raisedY, restingY, accuracy: 1,
            "La barra inferiore si è spostata di \(restingY - raisedY) punti con la tastiera alzata"
        )
    }
}
