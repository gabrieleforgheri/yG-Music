import XCTest
@testable import YGMusic

final class YGHomeTests: XCTestCase {

    /// Lo stesso colore della webapp (`mixColor` in `lib/mixes.ts`) per lo stesso mix.
    func testMixColorMatchesWebApp() {
        func color(_ id: String) -> UInt32 { RuscelloMix(id: id, kind: .daily, name: "1", artists: [], coverArt: nil).tintHex }
        XCTAssertEqual(color("mx-daily-1"), 0x4B9CFF)
        XCTAssertEqual(color("mx-radio-tr-3135556"), 0xB49BC8)
        XCTAssertEqual(color("mx-dw"), 0xB49BC8)
    }

    func testHomeDecodesServerShapeAndOldCopies() throws {
        let json = #"""
        {"recent":[{"id":"al-1","name":"A"}],"frequent":[],"forYou":[{"id":"al-2","name":"B","artist":"X","artistId":"ar-1","coverArt":"al-2"}],
         "lately":{"playlists":["liked","7"],"albums":[]},"because":[{"artist":{"id":"ar-1","name":"X"},"artists":[{"id":"ar-2","name":"Y"}]}],"charts":[]}
        """#
        let home = try JSONDecoder().decode(RuscelloHome.self, from: Data(json.utf8))
        XCTAssertEqual(home.lately.playlists, ["liked", "7"])
        XCTAssertEqual(home.forYou.first?.artist, "X")
        XCTAssertEqual(home.because.first?.artists.first?.name, "Y")
        // una copia salvata da una versione vecchia, senza le file nuove, non deve rompere la Home
        XCTAssertEqual(try JSONDecoder().decode(RuscelloHome.self, from: Data("{}".utf8)), RuscelloHome())
        XCTAssertEqual(try JSONDecoder().decode(Mixes.self, from: Data(#"{"daily":[]}"#.utf8)).forYou, [])
    }

    /// `/mix` coi tipi nati dopo la 2.0.2 (chiavi `repeat`, `charts`, `savedMore`) e con uno che
    /// questa versione non conosce: la lettura non fallisce, la tessera sconosciuta si scarta.
    func testMixesDecodeNewKindsAndSkipUnknown() throws {
        let json = #"""
        {"forYou":[{"id":"mx-dw","kind":"discover","name":"","artists":[],"coverArt":"al-1"},{"id":"mx-x","kind":"domani","name":"","artists":[],"coverArt":""}],
         "repeat":[{"id":"mx-or","kind":"repeat","name":"","artists":["A"],"coverArt":"al-2"},{"id":"mx-rw","kind":"rewind","name":"","artists":[],"coverArt":"al-3"}],
         "charts":[{"id":"mx-top-global","kind":"chart","name":"global","artists":[],"coverArt":"","featured":true},{"id":"mx-top-se","kind":"chart","name":"se","artists":[],"coverArt":"","featured":false}],
         "daily":[],"artist":[],"genre":[],"saved":[],"savedMore":[{"id":"mx-top-se","kind":"chart","name":"se","artists":[],"coverArt":""}]}
        """#
        let mixes = try JSONDecoder().decode(Mixes.self, from: Data(json.utf8))
        XCTAssertEqual(mixes.forYou.map(\.id), ["mx-dw"])
        XCTAssertEqual(mixes.repeat.map(\.title), ["On Repeat", "Repeat Rewind"])
        XCTAssertEqual(mixes.charts.filter { $0.featured == true }.map(\.id), ["mx-top-global"])
        XCTAssertEqual(mixes.charts.first?.title, t("Top 50 - %@", "Global"))
        XCTAssertEqual(mixes.savedMore.map(\.id), ["mx-top-se"])
        // il paese ha un nome, non il codice
        XCTAssertFalse(mixes.charts[1].title.hasSuffix(" se"))
        // Cerca: il mix chiamato per nome è il risultato principale, in italiano e in inglese
        XCTAssertEqual(mixes.find("top 50 svezia").top?.id, "mx-top-se")
        XCTAssertEqual(mixes.find("TOP 50 sweden").list.map(\.id), ["mx-top-se"])
        XCTAssertEqual(mixes.find("on repeat").top?.id, "mx-or")
        XCTAssertEqual(mixes.find("svezia").list.map(\.id), ["mx-top-se"])
        XCTAssertNil(mixes.find("svezia").top)
        XCTAssertTrue(mixes.find("vasco rossi").list.isEmpty)
        XCTAssertTrue(mixes.find(" - ").list.isEmpty)
        // la copia su disco della Home (`LibraryCache`, slot `ygHome`) si rilegge uguale
        XCTAssertEqual(try JSONDecoder().decode(Mixes.self, from: JSONEncoder().encode(mixes)), mixes)
    }

    func testMixTitles() {
        XCTAssertEqual(RuscelloMix(id: "mx-dw", kind: .discover, name: "", artists: [], coverArt: nil).title, t("Scoperta settimanale"))
        XCTAssertEqual(RuscelloMix(id: "mx-a", kind: .artist, name: "Mina", artists: ["Mina", "Battisti"], coverArt: nil).subtitle, t("%@ e altri", "Mina, Battisti"))
    }
}

final class ArtistGroupsTests: XCTestCase {

    private func album(_ types: [String]?, songs: Int) -> Album {
        Album(id: "al-1", name: "A", artist: nil, artistId: nil, coverArt: nil, songCount: songs, duration: nil,
              year: nil, genre: nil, created: nil, starred: nil, playCount: nil, releaseTypes: types, song: nil)
    }

    /// Come `releaseGroup` della webapp: prima il tipo OpenSubsonic, poi i brani.
    func testReleaseGroup() {
        XCTAssertEqual(album(["compilation"], songs: 20).releaseGroup, .compilation)
        XCTAssertEqual(album(["ep"], songs: 6).releaseGroup, .single)
        XCTAssertEqual(album(["album"], songs: 2).releaseGroup, .album)
        XCTAssertEqual(album(nil, songs: 3).releaseGroup, .single)
        XCTAssertEqual(album(nil, songs: 4).releaseGroup, .album)
    }

    func testArtistStatsPhotos() throws {
        let stats = try JSONDecoder().decode(ArtistStats.self, from: Data(#"{"avatar":"https://a/x.jpg","plays":{"tr-1":12}}"#.utf8))
        XCTAssertEqual(stats.photos.map(\.absoluteString), ["https://a/x.jpg"])
        XCTAssertEqual(stats.plays["tr-1"], 12)
        XCTAssertEqual(try JSONDecoder().decode(ArtistStats.self, from: Data("{}".utf8)).plays, [:])
    }
}
