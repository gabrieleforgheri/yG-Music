import XCTest
@testable import YGMusic

/// Gli stessi casi di `ruscello/app/src/lib/normalize.test.ts`.
final class NormalizeTests: XCTestCase {
    func testTurnsLoudSongsDownMoreNeverUp() {
        let loud = Loudness.normal.factor(gain: -12.8)
        let quiet = Loudness.normal.factor(gain: -4)
        XCTAssertLessThan(loud, quiet)
        XCTAssertEqual(loud, Float(pow(10, -8.8 / 20)), accuracy: 1e-6)
        XCTAssertEqual(Loudness.loud.factor(gain: 0), 1)
        XCTAssertLessThan(Loudness.quiet.factor(gain: -10), Loudness.normal.factor(gain: -10))
        XCTAssertEqual(Loudness.normal.factor(gain: nil), Loudness.normal.factor(gain: -9))
    }
}
