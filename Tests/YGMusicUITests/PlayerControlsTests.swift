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
            "YGMUSIC_SERVER": ProcessInfo.processInfo.environment["YGMUSIC_SERVER"] ?? "",
            "YGMUSIC_USER": ProcessInfo.processInfo.environment["YGMUSIC_USER"] ?? "",
            "YGMUSIC_PASSWORD": ProcessInfo.processInfo.environment["YGMUSIC_PASSWORD"] ?? "",
            "YGMUSIC_PLAY": (ProcessInfo.processInfo.environment["YGMUSIC_ALBUM"] ?? "") + ":full",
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

extension PlayerControlsTests {

    /// Scorrendo oltre il lettore, il play/pausa nella barra compatta deve rispondere.
    func testCompactBarPlayPauseWorksAfterScrolling() {
        let queueButton = app.buttons["player.queue"]
        XCTAssertTrue(queueButton.waitForExistence(timeout: 25), "Il lettore non si è aperto")

        // Si scorre in basso fino a far comparire la barra compatta.
        let scroll = app.scrollViews.firstMatch
        scroll.swipeUp()
        scroll.swipeUp()

        let compactPlay = app.buttons["compact.play"]
        XCTAssertTrue(compactPlay.waitForExistence(timeout: 5), "La barra compatta non è comparsa")

        let wasPlaying = compactPlay.label
        compactPlay.tap()
        // Dopo il tocco l'etichetta deve cambiare: da "pausa" a "riproduci" o viceversa.
        let predicate = NSPredicate(format: "label != %@", wasPlaying)
        let changed = XCTNSPredicateExpectation(predicate: predicate, object: compactPlay)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 4), .completed,
                       "Il play/pausa della barra compatta non ha risposto al tocco")
    }

    /// Il nome della sorgente in alto deve portare alla sua pagina.
    func testTappingSourceOpensAlbum() {
        let queueButton = app.buttons["player.queue"]
        XCTAssertTrue(queueButton.waitForExistence(timeout: 25), "Il lettore non si è aperto")

        let source = app.buttons["player.source"]
        XCTAssertTrue(source.exists, "Il nome della sorgente non è un pulsante")
        source.tap()

        let albumTitle = app.staticTexts["album.title"]
        XCTAssertTrue(albumTitle.waitForExistence(timeout: 6), "La pagina dell'album non si è aperta")
    }
}
