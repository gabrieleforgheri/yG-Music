import XCTest
@testable import Navify

/// La coda manuale deve sempre precedere la sorgente, anche mescolata.
@MainActor
final class QueueOrderingTests: XCTestCase {

    private func song(_ id: String) -> Song {
        Song(
            id: id, title: id, album: nil, albumId: nil, artist: nil, artistId: nil,
            coverArt: nil, duration: 200, track: nil, discNumber: nil, year: nil, genre: nil,
            suffix: nil, contentType: nil, bitRate: nil, size: nil, starred: nil,
            userRating: nil, playCount: nil, bpm: nil
        )
    }

    private func ids(_ songs: [Song]) -> [String] { songs.map(\.id) }

    /// Coda dopo il brano in corso, come la vede l'utente.
    private func upcoming(_ player: PlayerEngine) -> [String] {
        Array(ids(player.queue).dropFirst(player.currentIndex + 1))
    }

    func testAddToQueueGoesBeforeSourceSongs() {
        let player = PlayerEngine()
        player.play(songs: ["a", "b", "c", "d"].map(song), startAt: 0, context: .none)

        player.addToQueue([song("x")])

        XCTAssertEqual(upcoming(player), ["x", "b", "c", "d"])
    }

    func testPlayNextGoesAheadOfEarlierManualSongs() {
        let player = PlayerEngine()
        player.play(songs: ["a", "b", "c"].map(song), startAt: 0, context: .none)

        player.addToQueue([song("x")])
        player.playNext([song("y")])

        XCTAssertEqual(upcoming(player), ["y", "x", "b", "c"])
    }

    func testManualSongsStayFirstWhenShuffleTurnsOn() {
        let player = PlayerEngine()
        player.play(songs: ["a", "b", "c", "d", "e"].map(song), startAt: 0, context: .none)
        player.addToQueue([song("x"), song("y")])

        player.toggleShuffle()

        let after = upcoming(player)
        XCTAssertEqual(Array(after.prefix(2)), ["x", "y"], "I manuali devono restare davanti")
        XCTAssertEqual(Set(after.dropFirst(2)), Set(["b", "c", "d", "e"]), "La sorgente va tutta dopo")
    }

    func testManualSongsStayFirstWhenShuffleTurnsOff() {
        let player = PlayerEngine()
        player.play(songs: ["a", "b", "c", "d"].map(song), startAt: 0, context: .none)
        player.toggleShuffle()
        player.addToQueue([song("x")])

        player.toggleShuffle()

        XCTAssertEqual(upcoming(player), ["x", "b", "c", "d"])
    }

    func testStartingNewSourceClearsManualQueue() {
        let player = PlayerEngine()
        player.play(songs: ["a", "b"].map(song), startAt: 0, context: .none)
        player.addToQueue([song("x")])

        player.play(songs: ["p", "q"].map(song), startAt: 0, context: .none)

        XCTAssertEqual(upcoming(player), ["q"])
        XCTAssertEqual(player.manualCount, 0)
    }
}
