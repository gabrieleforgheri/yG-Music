import XCTest

/// Verifica che i comandi in fondo al lettore facciano quello che dicono.
///
/// È nato da un difetto segnalato: su alcuni brani i pulsanti dell'uscita audio
/// e della coda finivano per aprire la pagina dell'artista.
final class PlayerControlsTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment = [
            "NAVIFY_SERVER": ProcessInfo.processInfo.environment["NAVIFY_SERVER"] ?? "",
            "NAVIFY_USER": ProcessInfo.processInfo.environment["NAVIFY_USER"] ?? "",
            "NAVIFY_PASSWORD": ProcessInfo.processInfo.environment["NAVIFY_PASSWORD"] ?? "",
            "NAVIFY_PLAY": ProcessInfo.processInfo.environment["NAVIFY_PLAY"] ?? "",
        ]
        app.launch()
    }

    /// Il pulsante della coda deve aprire la coda, non la pagina dell'artista.
    func testQueueButtonOpensQueue() {
        let queueButton = app.buttons["player.queue"]
        XCTAssertTrue(queueButton.waitForExistence(timeout: 25), "Il lettore non si è aperto")
        queueButton.tap()

        let queueTitle = app.staticTexts["queue.title"]
        let artistTitle = app.staticTexts["artist.title"]
        XCTAssertTrue(
            queueTitle.waitForExistence(timeout: 6),
            "Toccando la coda è comparso altro. Pagina artista visibile: \(artistTitle.exists)"
        )
    }

    /// Il selettore dell'uscita audio non deve portare da nessuna parte.
    func testRouteButtonDoesNotNavigate() {
        let queueButton = app.buttons["player.queue"]
        XCTAssertTrue(queueButton.waitForExistence(timeout: 25), "Il lettore non si è aperto")

        let route = app.buttons["player.route"]
        XCTAssertTrue(route.exists, "Il selettore dell'uscita audio non è raggiungibile")
        route.tap()

        // Dopo il tocco non si deve essere finiti sulla pagina dell'artista.
        let artistTitle = app.staticTexts["artist.title"]
        XCTAssertFalse(
            artistTitle.waitForExistence(timeout: 4),
            "Il tocco sull'uscita audio ha aperto la pagina dell'artista"
        )
        XCTAssertTrue(queueButton.exists, "Il lettore è stato lasciato")
    }
}
