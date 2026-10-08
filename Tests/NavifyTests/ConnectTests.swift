import XCTest
@testable import Navify

final class ConnectTests: XCTestCase {

    /// La sessione ha la forma della webapp (`lib/queue.ts`): un browser deve poterla prendere.
    @MainActor
    func testSessionHasWebShape() throws {
        let player = PlayerEngine()
        let songs = (1...3).map { i in
            try! JSONDecoder().decode(Song.self, from: Data(#"{"id":"tr-\#(i)","title":"T\#(i)"}"#.utf8))
        }
        player.play(songs: songs, startAt: 1, context: PlaybackContext(kind: .album, title: "A", id: "al-1"))
        player.pause()
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ConnectSession(player: player))) as! [String: Any]
        let q = json["q"] as! [String: Any]
        XCTAssertEqual(q["index"] as? Int, 1)
        XCTAssertEqual((q["list"] as! [[String: Any]]).count, 3)
        XCTAssertEqual(((q["list"] as! [[String: Any]])[0]["song"] as! [String: Any])["id"] as? String, "tr-1")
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
