import XCTest
@testable import Navify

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

    func testMixTitles() {
        XCTAssertEqual(RuscelloMix(id: "mx-dw", kind: .discover, name: "", artists: [], coverArt: nil).title, t("Scoperta settimanale"))
        XCTAssertEqual(RuscelloMix(id: "mx-a", kind: .artist, name: "Mina", artists: ["Mina", "Battisti"], coverArt: nil).subtitle, t("%@ e altri", "Mina, Battisti"))
    }
}
