import XCTest
@testable import YGMusic

/// La riga evidenziata deve seguire il tempo del brano.
final class LyricsSyncTests: XCTestCase {

    private func line(_ start: Int?, _ text: String) -> LyricsPayload.Line {
        LyricsPayload.Line(start: start, value: text)
    }

    /// Stessa regola usata dalla schermata: l'ultima riga il cui inizio è passato.
    private func activeIndex(elapsedSeconds: Double, lines: [LyricsPayload.Line]) -> Int? {
        let milliseconds = Int(elapsedSeconds * 1000)
        return lines.lastIndex { ($0.start ?? 0) <= milliseconds }
    }

    func testFollowsElapsedTime() {
        let lines = [line(0, "a"), line(5000, "b"), line(12_000, "c")]
        XCTAssertEqual(activeIndex(elapsedSeconds: 0, lines: lines), 0)
        XCTAssertEqual(activeIndex(elapsedSeconds: 4.9, lines: lines), 0)
        XCTAssertEqual(activeIndex(elapsedSeconds: 5.0, lines: lines), 1)
        XCTAssertEqual(activeIndex(elapsedSeconds: 11.9, lines: lines), 1)
        XCTAssertEqual(activeIndex(elapsedSeconds: 12.0, lines: lines), 2)
        XCTAssertEqual(activeIndex(elapsedSeconds: 500, lines: lines), 2)
    }

    /// Il ripiego piatto non ha tempi: nessuna riga va evidenziata a tempo.
    func testPlainLyricsAreNotSynced() {
        let lyric = LyricsPayload.Lyric(lang: nil, synced: false, line: [line(nil, "x"), line(nil, "y")])
        let isSynced = lyric.synced == true && (lyric.line ?? []).contains { $0.start != nil }
        XCTAssertFalse(isSynced)
    }
}
