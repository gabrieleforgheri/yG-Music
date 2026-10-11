import XCTest
@testable import YGMusic

/// Gli stessi casi di `ruscello/app/src/lib/queue.test.ts`. Su `PlayQueue`, senza un
/// `PlayerEngine`: sull'iPhone le prove girano dentro l'app vera.
final class QueueOrderingTests: XCTestCase {

    private func songs(_ ids: String...) -> [Song] {
        ids.map { id in try! JSONDecoder().decode(Song.self, from: Data(#"{"id":"\#(id)","title":"\#(id)"}"#.utf8)) }
    }

    private func ids(_ q: PlayQueue) -> [String] { q.upcoming.map(\.song.id) }

    func testAddToQueueGoesBeforeSource() {
        let q = PlayQueue.start(songs("a", "b", "c", "d"), at: 0, shuffle: false).enqueuing(songs("x"), .last)
        XCTAssertEqual(ids(q), ["x", "b", "c", "d"])
    }

    func testPlayNextGoesAheadOfEarlierManual() {
        let q = PlayQueue.start(songs("a", "b", "c"), at: 0, shuffle: false)
            .enqueuing(songs("x"), .last).enqueuing(songs("y"), .next)
        XCTAssertEqual(ids(q), ["y", "x", "b", "c"])
    }

    func testManualStayFirstWhenShuffleTurnsOn() {
        let q = PlayQueue.start(songs("a", "b", "c", "d", "e"), at: 0, shuffle: false)
            .enqueuing(songs("x", "y"), .last).settingShuffle(true)
        XCTAssertEqual(Array(ids(q).prefix(2)), ["x", "y"])
        XCTAssertEqual(Set(ids(q).dropFirst(2)), ["b", "c", "d", "e"])
        XCTAssertEqual(q.current?.song.id, "a", "il brano in corso non cambia")
    }

    func testShuffleOffRestoresSourceOrderManualFirst() {
        let q = PlayQueue.start(songs("a", "b", "c", "d"), at: 0, shuffle: false)
            .settingShuffle(true).enqueuing(songs("x"), .last).settingShuffle(false)
        XCTAssertEqual(ids(q), ["x", "b", "c", "d"])
    }

    func testShuffleOnOffDoesNotDuplicateCurrent() {
        var q = PlayQueue.start(songs("a", "b", "c", "d"), at: 0, shuffle: false).settingShuffle(true).settingShuffle(false)
        XCTAssertEqual(ids(q), ["b", "c", "d"])
        q = q.settingShuffle(true)
        XCTAssertEqual(q.list.count, 4)
    }

    func testNewSourceClearsManual() {
        let old = PlayQueue.start(songs("a", "b"), at: 0, shuffle: false).enqueuing(songs("x"), .last)
        XCTAssertEqual(ids(PlayQueue.start(songs("p", "q"), at: 0, shuffle: old.shuffle)), ["q"])
    }

    func testShuffleStartsFromChosenSong() {
        let q = PlayQueue.start(songs("a", "b", "c", "d"), at: 2, shuffle: true)
        XCTAssertEqual(q.current?.song.id, "c")
        XCTAssertEqual(q.list.count, 4)
    }

    func testSameSongTwiceRemovesOnlyChosenEntry() {
        var q = PlayQueue.start(songs("a", "b"), at: 0, shuffle: false).enqueuing(songs("b"), .last)
        q = q.removing(q.upcoming[0].key)
        XCTAssertEqual(ids(q), ["b"])
    }

    func testMovingAcrossSectionsChangesManual() {
        var q = PlayQueue.start(songs("a", "b", "c"), at: 0, shuffle: false).enqueuing(songs("x"), .last)
        q = q.moving(from: 2, to: 0)
        XCTAssertEqual(ids(q), ["c", "x", "b"])
        XCTAssertTrue(q.upcoming[0].isManual)
        q = q.moving(from: 0, to: 2)
        XCTAssertEqual(ids(q), ["x", "b", "c"])
        XCTAssertFalse(q.upcoming[2].isManual)
    }

    func testEndOfQueue() {
        var q = PlayQueue.start(songs("a", "b"), at: 1, shuffle: false)
        XCTAssertNil(q.step(1, repeat: .off))
        XCTAssertEqual(q.step(1, repeat: .all), 0)
        q.index = 0
        XCTAssertEqual(q.step(-1, repeat: .off), 0)
        XCTAssertEqual(q.step(-1, repeat: .all), 1)
        XCTAssertEqual(ids(PlayQueue.start(songs("a", "b", "c"), at: 0, shuffle: false).clearingUpcoming()), [])
    }

    func testStartShuffledNeedNotStartFromFirst() {
        let q = PlayQueue.startShuffled(songs("a", "b", "c", "d"), random: { 0 })
        XCTAssertNotEqual(q.list[0].song.id, "a")
        XCTAssertTrue(q.shuffle)
        XCTAssertEqual(q.list.map(\.song.id).sorted(), ["a", "b", "c", "d"])
    }

    func testSmartShuffleOneEveryThreeAfterManual() {
        let q = PlayQueue.start(songs("a", "b", "c", "d", "e", "f", "g"), at: 0, shuffle: false)
            .enqueuing(songs("x"), .last).sprinkling(songs("s1", "s2", "s3"))
        XCTAssertEqual(ids(q), ["x", "b", "c", "d", "s1", "e", "f", "g", "s2"])
        XCTAssertEqual(q.upcoming.filter(\.isSuggested).count, 2)
        XCTAssertEqual(ids(q.sprinkling(songs("t1"))), ["x", "b", "c", "d", "t1", "e", "f", "g"])
    }

    func testSmartShuffleOffDropsSuggestionsKeepsKept() {
        var q = PlayQueue.start(songs("a", "b", "c", "d", "e", "f", "g"), at: 0, shuffle: true, random: { 0.99 })
            .sprinkling(songs("s1", "s2"))
        q = q.keeping(q.upcoming.first { $0.song.id == "s2" }!.key).settingShuffle(false)
        XCTAssertEqual(q.current?.song.id, "a")
        XCTAssertEqual(ids(q), ["b", "c", "d", "e", "f", "g", "s2"])
    }

    func testRenewKeepsFlags() {
        var e = PlayQueue.entry(songs("a")[0], manual: true)
        e.suggested = true
        let r = PlayQueue.renew(e)
        XCTAssertNotEqual(r.key, e.key)
        XCTAssertTrue(r.isManual)
        XCTAssertTrue(r.isSuggested)
    }

    func testSmartShuffleSkipsCurrentSong() {
        let q = PlayQueue.start(songs("a", "b", "c", "d"), at: 0, shuffle: false).sprinkling(songs("a", "s1"))
        XCTAssertEqual(ids(q), ["b", "c", "d", "s1"])
    }

    func testAutoplayAfterEverythingOutsideSource() {
        var q = PlayQueue.start(songs("a", "b"), at: 1, shuffle: false).autoplaying(songs("x", "b", "y", "x"))
        XCTAssertEqual(q.list.map(\.song.id), ["a", "b", "x", "y"])
        XCTAssertTrue(q.upcoming.allSatisfy(\.isAuto))
        XCTAssertEqual(q.source.map(\.song.id), ["a", "b"])
        q = q.enqueuing(songs("m"), .last)
        XCTAssertEqual(ids(q), ["m", "x", "y"])
        XCTAssertEqual(q.autoplaying(songs("x")), q)
        XCTAssertFalse(PlayQueue.start(songs("c"), at: 0, shuffle: false).list.contains(where: \.isAuto))
    }
}
