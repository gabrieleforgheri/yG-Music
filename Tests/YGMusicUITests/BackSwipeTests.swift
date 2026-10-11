import XCTest

/// Il ritorno con lo scorrimento dal bordo sinistro deve funzionare nelle
/// pagine di dettaglio, che nascondono la barra di sistema.
final class BackSwipeTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(route: String) {
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment = [
            "YGMUSIC_SERVER": env["YGMUSIC_SERVER"] ?? "",
            "YGMUSIC_USER": env["YGMUSIC_USER"] ?? "",
            "YGMUSIC_PASSWORD": env["YGMUSIC_PASSWORD"] ?? "",
            "YGMUSIC_ROUTE": route,
        ]
        app.launch()
    }

    /// Scorrimento dal bordo sinistro verso destra, come col dito.
    private func swipeBackFromEdge() {
        // La pagina finisce di comporsi (immagine, colore) dopo il titolo.
        sleep(1)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    func testBackSwipeLeavesAlbum() {
        launch(route: "album:" + (ProcessInfo.processInfo.environment["YGMUSIC_ALBUM"] ?? ""))
        let title = app.staticTexts["album.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), "L'album non si è aperto")

        swipeBackFromEdge()
        // Al primo avvio dopo l'installazione la pagina è ancora impegnata a
        // caricare (copertina, colore) e il primo scorrimento sintetico può
        // cadere nel vuoto: un secondo tentativo distingue quel caso da un
        // ritorno davvero rotto.
        if !waitToDisappear(title, timeout: 3) { swipeBackFromEdge() }

        XCTAssertTrue(
            waitToDisappear(title, timeout: 4),
            "Lo scorrimento dal bordo non ha chiuso la pagina dell'album"
        )
    }

    func testBackSwipeLeavesArtist() {
        launch(route: "artist:" + (ProcessInfo.processInfo.environment["YGMUSIC_ARTIST"] ?? ""))
        let title = app.staticTexts["artist.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), "L'artista non si è aperto")

        swipeBackFromEdge()

        XCTAssertTrue(
            waitToDisappear(title, timeout: 4),
            "Lo scorrimento dal bordo non ha chiuso la pagina dell'artista"
        )
    }

    private func waitToDisappear(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: gone, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
