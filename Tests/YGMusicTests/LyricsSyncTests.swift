import XCTest
@testable import YGMusic

/// La riga evidenziata deve seguire il tempo del brano.
final class LyricsSyncTests: XCTestCase {

    private func lyric(synced: Bool, _ lines: [(Int?, String)]) -> LyricsPayload.Lyric {
        LyricsPayload.Lyric(lang: nil, synced: synced, line: lines.map { LyricsPayload.Line(start: $0.0, value: $0.1) })
    }

    /// La regola della schermata: l'ultima riga il cui inizio è passato.
    func testFollowsElapsedTime() {
        let l = lyric(synced: true, [(1000, "a"), (5000, "b"), (12_000, "c")])
        XCTAssertNil(l.activeIndex(at: 0.5))
        XCTAssertEqual(l.activeIndex(at: 1), 0)
        XCTAssertEqual(l.activeIndex(at: 4.9), 0)
        XCTAssertEqual(l.activeIndex(at: 5.0), 1)
        XCTAssertEqual(l.activeIndex(at: 11.9), 1)
        XCTAssertEqual(l.activeIndex(at: 12.0), 2)
        XCTAssertEqual(l.activeIndex(at: 500), 2)
    }

    /// Il ripiego piatto non ha tempi: nessuna riga va evidenziata a tempo.
    func testPlainLyricsAreNotSynced() {
        let l = lyric(synced: false, [(nil, "x"), (nil, "y")])
        XCTAssertFalse(l.isSynced)
        XCTAssertNil(l.activeIndex(at: 30))
    }

    /// L'anteprima parte dalla riga in corso; senza tempi dalla prima (mostrava solo l'ultima).
    func testPreviewStartsAtTheCurrentLine() {
        let synced = lyric(synced: true, [(0, "a"), (5000, "b"), (9000, ""), (12_000, "d"), (15_000, "e"), (18_000, "f")])
        XCTAssertEqual(synced.preview(at: 6), ["b", "♪", "d", "e"])
        XCTAssertEqual(synced.preview(at: 100), ["f"])
        let plain = lyric(synced: false, [(nil, "x"), (nil, "y"), (nil, "z")])
        XCTAssertEqual(plain.preview(at: 100), ["x", "y", "z"])
    }
}
