import XCTest

/// Toccare un brano in una lista deve avviarne la riproduzione.
///
/// È nato da una regressione: una vista trasparente aggiunta per lo
/// scorrimento laterale copriva le righe e i tocchi non arrivavano più.
final class SongRowTapTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment = [
            "YGMUSIC_SERVER": env["YGMUSIC_SERVER"] ?? "",
            "YGMUSIC_USER": env["YGMUSIC_USER"] ?? "",
            "YGMUSIC_PASSWORD": env["YGMUSIC_PASSWORD"] ?? "",
            "YGMUSIC_ROUTE": "album:" + (env["YGMUSIC_ALBUM"] ?? ""),
        ]
        app.launch()
    }

    func testTappingSongInAlbumStartsPlayback() {
        let firstRow = app.otherElements["song.row.0"]
        XCTAssertTrue(firstRow.waitForExistence(timeout: 25), "La lista dell'album non è comparsa")

        // Il titolo del brano nella riga: dopo il tocco deve essere quello in riproduzione.
        let rowTitle = firstRow.staticTexts.firstMatch.label
        XCTAssertFalse(rowTitle.isEmpty, "La riga non ha un titolo leggibile")

        firstRow.tap()

        let miniPlayer = app.otherElements["miniplayer"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 8), "Il mini player non è comparso")

        // Il mini player deve mostrare proprio il brano toccato.
        let showsTapped = NSPredicate { _, _ in
            miniPlayer.staticTexts.allElementsBoundByIndex.contains { $0.label == rowTitle }
        }
        let expectation = XCTNSPredicateExpectation(predicate: showsTapped, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [expectation], timeout: 8), .completed,
            "Il tocco sul brano non lo ha messo in riproduzione: il mini player mostra altro"
        )
    }
}
