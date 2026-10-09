import XCTest
@testable import Navify

final class ConnectTests: XCTestCase {

    /// La sessione ha la forma della webapp (`lib/queue.ts`): un browser deve poterla prendere.
    /// Senza un `PlayerEngine` vero: sull'iPhone le prove girano dentro l'app, e un lettore
    /// che suona scriverebbe la sessione salvata e i recenti dell'utente.
    func testSessionHasWebShape() throws {
        let songs = try (1...3).map { i in
            try JSONDecoder().decode(Song.self, from: Data(#"{"id":"tr-\#(i)","title":"T\#(i)"}"#.utf8))
        }
        let queue = PlayQueue.start(Array(songs.prefix(2)), at: 1, shuffle: false).enqueuing([songs[2]], .last)
        let session = ConnectSession(q: queue, context: PlaybackContext(kind: .album, title: "A", id: "al-1"), repeatMode: .off)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(session)) as! [String: Any]
        let q = json["q"] as! [String: Any]
        let list = q["list"] as! [[String: Any]]
        XCTAssertEqual(q["index"] as? Int, 1)
        XCTAssertEqual(list.count, 3)
        XCTAssertEqual((list[0]["song"] as! [String: Any])["id"] as? String, "tr-1")
        XCTAssertEqual(list[2]["manual"] as? Bool, true)
        XCTAssertNil(list[0]["manual"])
        XCTAssertNotNil(q["source"] as? [Any])
        XCTAssertEqual(q["shuffle"] as? Bool, false)
        XCTAssertEqual((json["context"] as! [String: Any])["kind"] as? String, "album")
        XCTAssertEqual(json["repeat"] as? String, "off")
    }

    func testContextKinds() {
        XCTAssertEqual(ConnectSession.context(PlaybackContext(kind: .mix, title: "Daily Mix 1", id: "mx-daily-1")).kind, "playlist")
        XCTAssertEqual(ConnectSession.context(PlaybackContext(kind: .mix, title: "Rock", id: "Rock")).kind, "genre")
        XCTAssertEqual(ConnectSession.context(PlaybackContext(kind: .radio, title: "Radio", id: "ar-1")).kind, "queue")
        XCTAssertEqual(ConnectSession.context(.none).kind, "queue")
    }
}
