import SwiftUI
import UniformTypeIdentifiers

/// Veste grafica dell'app: colori, carattere, misure e varianti di layout.
///
/// Si legge da un file JSON. Ogni chiave è facoltativa e ricade sul valore
/// predefinito, le chiavi sconosciute sono ignorate. I valori sbagliati sono
/// rifiutati con un errore che nomina la chiave: il file arriva dall'utente.
struct ThemeSpec: Equatable {

    enum Scheme: String, Codable, CaseIterable { case dark, light }

    enum FontFamily: String, Codable, CaseIterable { case jakarta, system, rounded, serif, mono }

    enum ColorKey: String, CaseIterable {
        case base, surface, surfaceHighlight, field, black, libraryContent, onLight, sheet
        case accent, accentBright, onAccent
        case textPrimary, textSecondary, textTertiary
        case artworkPlaceholder, divider, track
        case error, likedTint, likedTintLight
    }

    enum MetricKey: String, CaseIterable {
        case screenPadding, sectionSpacing, cardSpacing
        case shelfCard, rowArtwork, rowVerticalPadding, quickPickArtwork
        case miniPlayerHeight, miniPlayerInset, tabBarHeight
        case artworkRadius, cardRadius, miniPlayerRadius, sheetRadius
        case headerPlayButton

        /// Intervallo ammesso: i raggi da 0 a 40, le altre misure entro metà
        /// e una volta e mezza il valore predefinito, perché l'impaginazione regga.
        var range: ClosedRange<CGFloat> {
            if rawValue.hasSuffix("Radius") { return 0...40 }
            let base = ThemeSpec.defaultMetrics[self] ?? 0
            return (base * 0.5)...(base * 1.5)
        }
    }

    /// Varianti di impaginazione: ognuna è disegnata nel codice, il tema sceglie quale usare.
    struct Layout: Equatable, Codable {
        enum TabBar: String, Codable, CaseIterable { case classic, floating }
        enum PlayerBackground: String, Codable, CaseIterable { case gradient, blur, solid }
        enum Home: String, Codable, CaseIterable { case shelves, grid }
        enum ArtistShape: String, Codable, CaseIterable { case circle, rounded }

        var tabBar = TabBar.classic
        var tabLabels = true
        var playerBackground = PlayerBackground.gradient
        var home = Home.shelves
        var rowArtwork = true
        var artistShape = ArtistShape.circle

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tabBar = try c.decodeIfPresent(TabBar.self, forKey: .tabBar) ?? tabBar
            tabLabels = try c.decodeIfPresent(Bool.self, forKey: .tabLabels) ?? tabLabels
            playerBackground = try c.decodeIfPresent(PlayerBackground.self, forKey: .playerBackground) ?? playerBackground
            home = try c.decodeIfPresent(Home.self, forKey: .home) ?? home
            rowArtwork = try c.decodeIfPresent(Bool.self, forKey: .rowArtwork) ?? rowArtwork
            artistShape = try c.decodeIfPresent(ArtistShape.self, forKey: .artistShape) ?? artistShape
        }
    }

    var name = "yG Music"
    var scheme = Scheme.dark
    var font = FontFamily.jakarta
    /// Colori come RGBA a 32 bit (`0xRRGGBBAA`).
    var colors: [ColorKey: UInt32] = Self.defaultColors
    var metrics: [MetricKey: CGFloat] = Self.defaultMetrics
    var layout = Layout()

    init() {}

    func color(_ key: ColorKey) -> SwiftUI.Color {
        let rgba = colors[key] ?? Self.defaultColors[key] ?? 0xFF
        return SwiftUI.Color(
            .sRGB,
            red: Double((rgba >> 24) & 0xFF) / 255,
            green: Double((rgba >> 16) & 0xFF) / 255,
            blue: Double((rgba >> 8) & 0xFF) / 255,
            opacity: Double(rgba & 0xFF) / 255
        )
    }

    func metric(_ key: MetricKey) -> CGFloat {
        metrics[key] ?? Self.defaultMetrics[key] ?? 0
    }

    // MARK: - Valori predefiniti

    /// Tema yG Music: i colori di yG Music sul web (e del primo Navify),
    /// fondo #121212 e verde #1DB954.
    static let defaultColors: [ColorKey: UInt32] = [
        .base: 0x121212FF,
        .surface: 0x181818FF,
        .surfaceHighlight: 0x242424FF,
        .field: 0x2A2A2AFF,
        .black: 0x000000FF,
        .libraryContent: 0x0B0B0BFF,
        .onLight: 0x121212FF,
        .sheet: 0x1F1F1FFF,
        .accent: 0x1DB954FF,
        .accentBright: 0x1ED760FF,
        .onAccent: 0x000000FF,
        .textPrimary: 0xFFFFFFFF,
        .textSecondary: 0xB3B3B3FF,
        .textTertiary: 0x6A6A6AFF,
        .artworkPlaceholder: 0x282828FF,
        .divider: 0xFFFFFF14,
        .track: 0xFFFFFF4D,
        .error: 0xF15E6CFF,
        .likedTint: 0x5038A0FF,
        .likedTintLight: 0x8E8EE5FF
    ]

    static let defaultMetrics: [MetricKey: CGFloat] = [
        .screenPadding: 16,
        .sectionSpacing: 24,
        .cardSpacing: 14,
        .shelfCard: 146,
        .rowArtwork: 48,
        .rowVerticalPadding: 7,
        .quickPickArtwork: 52,
        .miniPlayerHeight: 56,
        .miniPlayerInset: 8,
        .tabBarHeight: 49,
        .artworkRadius: 4,
        .cardRadius: 8,
        .miniPlayerRadius: 6,
        .sheetRadius: 16,
        .headerPlayButton: 52
    ]

    // MARK: - Esadecimale

    /// Accetta `#RRGGBB` o `#RRGGBBAA`, con o senza cancelletto.
    static func parseHex(_ text: String) -> UInt32? {
        var hex = text.trimmingCharacters(in: .whitespaces)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6 || hex.count == 8,
              hex.allSatisfy(\.isHexDigit),
              let value = UInt32(hex, radix: 16)
        else { return nil }
        return hex.count == 6 ? (value << 8) | 0xFF : value
    }

    static func formatHex(_ rgba: UInt32) -> String {
        rgba & 0xFF == 0xFF
            ? String(format: "#%06X", rgba >> 8)
            : String(format: "#%08X", rgba)
    }
}

// MARK: - JSON

enum ThemeError: LocalizedError, Equatable {
    case invalidColor(key: String, value: String)
    case invalidNumber(key: String)
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .invalidColor(let key, let value):
            return t("Colore non valido per \"%@\": %@", key, value)
        case .invalidNumber(let key):
            return t("Valore non valido per \"%@\".", key)
        case .tooLarge:
            return t("Il file è troppo grande per essere un tema.")
        }
    }

    /// Testo da mostrare per qualsiasi errore di lettura di un tema.
    static func message(for error: Error) -> String {
        if let error = error as? ThemeError { return error.errorDescription ?? "" }
        guard let error = error as? DecodingError else { return error.localizedDescription }
        let context: DecodingError.Context
        switch error {
        case .dataCorrupted(let c), .typeMismatch(_, let c), .valueNotFound(_, let c), .keyNotFound(_, let c):
            context = c
        @unknown default:
            return t("Il file non è un tema valido.")
        }
        let path = context.codingPath.map(\.stringValue).joined(separator: ".")
        return path.isEmpty
            ? t("Il file non è un tema valido.")
            : t("Valore non valido per \"%@\".", path)
    }
}

extension ThemeSpec: Codable {

    private enum CodingKeys: String, CodingKey {
        case name, scheme, font, colors, metrics, layout
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? name
        scheme = try c.decodeIfPresent(Scheme.self, forKey: .scheme) ?? scheme
        font = try c.decodeIfPresent(FontFamily.self, forKey: .font) ?? font
        layout = try c.decodeIfPresent(Layout.self, forKey: .layout) ?? layout

        for (name, text) in try c.decodeIfPresent([String: String].self, forKey: .colors) ?? [:] {
            guard let key = ColorKey(rawValue: name) else { continue }
            guard let value = Self.parseHex(text) else {
                throw ThemeError.invalidColor(key: "colors.\(name)", value: text)
            }
            colors[key] = value
        }
        for (name, value) in try c.decodeIfPresent([String: Double].self, forKey: .metrics) ?? [:] {
            guard let key = MetricKey(rawValue: name) else { continue }
            guard value.isFinite else { throw ThemeError.invalidNumber(key: "metrics.\(name)") }
            metrics[key] = min(max(CGFloat(value), key.range.lowerBound), key.range.upperBound)
        }
    }

    /// Scrive tutte le chiavi, così il file esportato fa da modello completo.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(scheme, forKey: .scheme)
        try c.encode(font, forKey: .font)
        try c.encode(
            Dictionary(uniqueKeysWithValues: ColorKey.allCases.map { ($0.rawValue, Self.formatHex(colors[$0] ?? 0xFF)) }),
            forKey: .colors
        )
        try c.encode(
            Dictionary(uniqueKeysWithValues: MetricKey.allCases.map { ($0.rawValue, Double(metric($0))) }),
            forKey: .metrics
        )
        try c.encode(layout, forKey: .layout)
    }

    static func decode(_ data: Data) throws -> ThemeSpec {
        guard data.count <= 256 * 1024 else { throw ThemeError.tooLarge }
        return try JSONDecoder().decode(ThemeSpec.self, from: data)
    }

    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }
}

// MARK: - Tema attivo

/// Tema in uso: uno di quelli inclusi nell'app o uno importato dall'utente.
final class ThemeStore: ObservableObject {

    static let shared = ThemeStore()

    struct Preset: Identifiable {
        let id: String
        let name: String
    }

    /// Temi inclusi. Il primo è il predefinito e coincide con `ThemeSpec()`;
    /// gli altri stanno in `Resources/Themes/theme-<id>.json`.
    static let presets: [Preset] = [
        Preset(id: "yg", name: "yG Music"),
        Preset(id: "navify", name: "Navify"),
        Preset(id: "chiaro", name: "Navify Chiaro"),
        Preset(id: "notte", name: "Notte")
    ]

    /// Scelta registrata quando il tema viene da un file importato.
    static let customID = "custom"

    /// Letto da `Theme` a ogni accesso; cambia solo passando da `select` o `importTheme`.
    private(set) static var current: ThemeSpec = loadInitial()

    /// Cresce a ogni cambio di tema: l'interfaccia la usa come identità per ridisegnarsi.
    @Published private(set) var revision = 0

    private static let selectionKey = "theme"

    static var selection: String {
        UserDefaults.standard.string(forKey: selectionKey) ?? presets[0].id
    }

    static var customURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("theme.json")
    }

    static func preset(_ id: String) -> ThemeSpec {
        guard id != presets[0].id,
              let url = Bundle.main.url(forResource: "theme-\(id)", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let spec = try? ThemeSpec.decode(data)
        else { return ThemeSpec() }
        return spec
    }

    private static func loadInitial() -> ThemeSpec {
        #if DEBUG
        if let id = DebugAutoLogin.theme {
            // Un percorso a un file .json del Mac prova un tema senza importarlo.
            if id.hasSuffix(".json"),
               let data = try? Data(contentsOf: URL(fileURLWithPath: id)),
               let spec = try? ThemeSpec.decode(data) {
                return spec
            }
            return preset(id)
        }
        #endif
        if selection == customID,
           let data = try? Data(contentsOf: customURL),
           let spec = try? ThemeSpec.decode(data) {
            return spec
        }
        return preset(selection)
    }

    func select(_ id: String) {
        apply(Self.preset(id), selection: id)
    }

    /// Legge un tema scelto dall'utente, lo conserva e lo applica.
    /// Un file non valido lascia tutto com'era.
    func importTheme(from url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 256 * 1024 {
            throw ThemeError.tooLarge
        }
        let data = try Data(contentsOf: url)
        let spec = try ThemeSpec.decode(data)
        try FileManager.default.createDirectory(
            at: Self.customURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: Self.customURL, options: .atomic)
        apply(spec, selection: Self.customID)
    }

    private func apply(_ spec: ThemeSpec, selection: String) {
        Self.current = spec
        UserDefaults.standard.set(selection, forKey: Self.selectionKey)
        AppAppearance.apply()
        revision += 1
    }
}

/// Il tema attivo come file da condividere, con tutte le chiavi: fa da modello.
struct ThemeFile: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { _ in ThemeStore.current.encoded() }
            .suggestedFileName("yG-Music-tema.json")
    }
}
