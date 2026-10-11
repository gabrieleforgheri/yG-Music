import XCTest
@testable import YGMusic

/// I campi che Ruscello aggiunge alle risposte Subsonic.
final class RuscelloModelsTests: XCTestCase {

    func testAlbumAndSongExtras() throws {
        let json = #"""
        {"subsonic-response":{"status":"ok","album":{"id":"al-1","name":"A",
         "releaseDate":{"year":2024,"month":3,"day":8},"recordLabels":[{"name":"Etichetta"}],
         "releaseTypes":["single"],
         "song":[{"id":"tr-1","title":"T","explicitStatus":"explicit","replayGain":{"trackGain":-7.5}}]}}}
        """#
        let album = try XCTUnwrap(JSONDecoder().decode(SubsonicEnvelope<AlbumPayload>.self, from: Data(json.utf8)).response.album)
        XCTAssertEqual(album.releaseDate?.year, 2024)
        XCTAssertNotNil(album.releaseDate?.date)
        XCTAssertEqual(album.recordLabels?.first?.name, "Etichetta")
        XCTAssertEqual(album.releaseTypes, ["single"])
        XCTAssertTrue(album.tracks[0].isExplicit)
        XCTAssertEqual(album.tracks[0].replayGain?.trackGain, -7.5)
    }

    func testNavidromeAnswerWithoutExtrasStillDecodes() throws {
        let json = #"{"subsonic-response":{"status":"ok","type":"navidrome","album":{"id":"1","name":"A","song":[{"id":"2","title":"T"}]}}}"#
        let album = try XCTUnwrap(JSONDecoder().decode(SubsonicEnvelope<AlbumPayload>.self, from: Data(json.utf8)).response.album)
        XCTAssertNil(album.releaseDate)
        XCTAssertFalse(album.tracks[0].isExplicit)
        let status = try JSONDecoder().decode(SubsonicEnvelope<SubsonicStatus>.self, from: Data(json.utf8)).response
        XCTAssertEqual(status.type, "navidrome")
        XCTAssertFalse(Credentials(baseURL: URL(string: "https://x")!, username: "u", password: "p", serverType: status.type).isRuscello)
    }
}
