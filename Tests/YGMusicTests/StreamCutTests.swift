import XCTest
@testable import YGMusic

/// Lo stream che Ruscello taglia (`stream?timeOffset=`) comincia sul frame che contiene
/// l'istante chiesto: l'app deve calcolare lo stesso punto del server (`ruscello/src/flaccut.ts`).
@MainActor
final class StreamCutTests: XCTestCase {

    /// I valori misurati l'11/10/2026 suonando con AVPlayer gli stream tagliati dal server.
    func testStartsWhereTheServerCuts() {
        XCTAssertEqual(PlayerEngine.cutStart(ms: 90_000), 89.9077, accuracy: 0.0001)
        XCTAssertEqual(PlayerEngine.cutStart(ms: 123_456), 123.4373, accuracy: 0.0001)
        XCTAssertEqual(PlayerEngine.cutStart(ms: 201_337), 201.2706, accuracy: 0.0001)
        // dentro il primo frame si parte da capo
        XCTAssertEqual(PlayerEngine.cutStart(ms: 92), 0)
        // un file a 48 kHz in blocchi da 1152 ha un'altra griglia
        XCTAssertEqual(PlayerEngine.cutStart(ms: 1000, rate: 48_000, block: 1152), Double(41 * 1152) / 48_000, accuracy: 1e-9)
    }

    func testReadsTheGridFromAFlacHeader() throws {
        // fLaC, blocco STREAMINFO (34 byte): blocchi 4096-4096, poi 44100 Hz nei 20 bit della frequenza
        var bytes: [UInt8] = Array("fLaC".utf8) + [0x00, 0, 0, 34, 0x10, 0x00, 0x10, 0x00, 0, 0, 0, 0, 0, 0, 0x0A, 0xC4, 0x42, 0xF0]
        bytes += [UInt8](repeating: 0, count: 24)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("griglia-\(UUID().uuidString).flac")
        try Data(bytes).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let grid = try XCTUnwrap(PlayerEngine.flacGrid(url))
        XCTAssertEqual(grid.rate, 44_100)
        XCTAssertEqual(grid.block, 4096)

        // non un FLAC: niente griglia, vale quella di Deezer
        try Data("ID3 e poi un mp3 qualunque, lungo abbastanza".utf8).write(to: url)
        XCTAssertNil(PlayerEngine.flacGrid(url))
    }
}
