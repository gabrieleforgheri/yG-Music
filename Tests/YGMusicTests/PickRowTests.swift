import XCTest
@testable import YGMusic

final class PickRowTests: XCTestCase {

    private func song(_ id: String, genre: String? = nil) -> Song {
        let genreField = genre.map { #","genre":"\#($0)""# } ?? ""
        return try! JSONDecoder().decode(Song.self, from: Data(#"{"id":"\#(id)","title":"\#(id)"\#(genreField)}"#.utf8))
    }

    func testOnePickEveryThreeRows() {
        let rows = PickRow.interleave(["a", "b", "c", "d", "e", "f", "g"].map { song($0) }, [song("s1"), song("s2"), song("s3")])
        let ids = rows.map { row -> String in
            switch row {
            case .track(_, let s): return s.id
            case .pick(let s): return "+" + s.id
            }
        }
        XCTAssertEqual(ids, ["a", "b", "c", "+s1", "d", "e", "f", "+s2", "g"])
    }

    func testTopGenresOnlyFromMinSongsMostCommonFirst() {
        let songs = [song("1", genre: "Rock"), song("2", genre: "Pop"), song("3", genre: "Pop"), song("4"), song("5", genre: "Jazz")]
        XCTAssertEqual(PickRow.topGenres(songs, min: 6, max: 3), [])
        XCTAssertEqual(PickRow.topGenres(songs, min: 5, max: 2), ["Pop", "Jazz"])
    }
}
