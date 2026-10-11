import XCTest
@testable import YGMusic

/// Un tema arriva da un file dell'utente: quello che manca ricade sul
/// predefinito, quello che è sbagliato viene rifiutato senza toccare nulla.
final class ThemeSpecTests: XCTestCase {

    private func decode(_ json: String) throws -> ThemeSpec {
        try ThemeSpec.decode(Data(json.utf8))
    }

    func testPartialThemeKeepsDefaultsForMissingKeys() throws {
        let spec = try decode(##"{"colors":{"accent":"#112233"},"layout":{"home":"grid"}}"##)

        XCTAssertEqual(spec.colors[.accent], 0x112233FF)
        XCTAssertEqual(spec.colors[.base], ThemeSpec.defaultColors[.base])
        XCTAssertEqual(spec.layout.home, .grid)
        XCTAssertEqual(spec.layout.tabBar, .classic)
        XCTAssertEqual(spec.font, .jakarta)
    }

    func testUnknownKeysAreIgnored() throws {
        let spec = try decode(##"{"colors":{"nonEsiste":"#000000"},"altro":1}"##)
        XCTAssertEqual(spec, ThemeSpec())
    }

    func testInvalidColorIsRejectedNamingTheKey() {
        XCTAssertThrowsError(try decode(##"{"colors":{"accent":"verde"}}"##)) { error in
            XCTAssertEqual(error as? ThemeError, .invalidColor(key: "colors.accent", value: "verde"))
        }
    }

    func testUnknownLayoutValueIsRejectedNamingTheKey() {
        XCTAssertThrowsError(try decode(##"{"layout":{"tabBar":"sideways"}}"##)) { error in
            XCTAssertTrue(ThemeError.message(for: error).contains("layout.tabBar"))
        }
    }

    func testMetricsAreClampedToWorkableRanges() throws {
        let spec = try decode(##"{"metrics":{"artworkRadius":99,"shelfCard":1000,"rowArtwork":1}}"##)

        XCTAssertEqual(spec.metric(.artworkRadius), 40)
        XCTAssertEqual(spec.metric(.shelfCard), 146 * 1.5)
        XCTAssertEqual(spec.metric(.rowArtwork), 48 * 0.5)
    }

    func testOversizedFileIsRejected() {
        let data = Data(repeating: 0x20, count: 300 * 1024)
        XCTAssertThrowsError(try ThemeSpec.decode(data)) { error in
            XCTAssertEqual(error as? ThemeError, .tooLarge)
        }
    }

    func testHexParsing() {
        XCTAssertEqual(ThemeSpec.parseHex("#FFFFFF80"), 0xFFFFFF80)
        XCTAssertEqual(ThemeSpec.parseHex("0a0b0c"), 0x0A0B0CFF)
        XCTAssertNil(ThemeSpec.parseHex("#abc"))
        XCTAssertNil(ThemeSpec.parseHex("#12345G"))
        XCTAssertEqual(ThemeSpec.formatHex(0x0A0B0CFF), "#0A0B0C")
        XCTAssertEqual(ThemeSpec.formatHex(0xFFFFFF14), "#FFFFFF14")
    }

    func testExportedThemeReadsBackIdentical() throws {
        var spec = try decode(##"{"name":"Prova","scheme":"light","font":"serif","colors":{"divider":"#00000022"}}"##)
        spec.layout.playerBackground = .blur
        spec.layout.artistShape = .rounded

        XCTAssertEqual(try ThemeSpec.decode(spec.encoded()), spec)
    }

    func testDefaultThemeIsYGMusic() {
        XCTAssertEqual(ThemeStore.presets.first?.id, "yg")
        XCTAssertEqual(ThemeSpec().colors[.accent], 0x1DB954FF)
        XCTAssertEqual(ThemeSpec().colors[.base], 0x121212FF)
    }

    func testBundledPresetsAreValid() throws {
        let bundle = Bundle(for: ThemeStore.self)
        for preset in ThemeStore.presets.dropFirst() {
            let url = try XCTUnwrap(bundle.url(forResource: "theme-\(preset.id)", withExtension: "json"), preset.id)
            let spec = try ThemeSpec.decode(Data(contentsOf: url))
            XCTAssertEqual(spec.name, preset.name)
            XCTAssertNotEqual(spec, ThemeSpec(), preset.id)
        }
    }

    func testImportAppliesValidThemeAndKeepsCurrentOnInvalidOne() throws {
        let store = ThemeStore.shared
        defer { store.select(ThemeStore.presets[0].id) }
        let folder = FileManager.default.temporaryDirectory

        let good = folder.appendingPathComponent("tema-buono.json")
        try Data(##"{"name":"Importato","colors":{"accent":"#123456"}}"##.utf8).write(to: good)
        let revision = store.revision
        try store.importTheme(from: good)

        XCTAssertEqual(ThemeStore.current.name, "Importato")
        XCTAssertEqual(ThemeStore.selection, ThemeStore.customID)
        XCTAssertEqual(store.revision, revision + 1)
        XCTAssertEqual(try ThemeSpec.decode(Data(contentsOf: ThemeStore.customURL)).name, "Importato")

        let bad = folder.appendingPathComponent("tema-rotto.json")
        try Data(##"{"colors":{"accent":"verde"}}"##.utf8).write(to: bad)
        XCTAssertThrowsError(try store.importTheme(from: bad))
        XCTAssertEqual(ThemeStore.current.name, "Importato")
    }
}
