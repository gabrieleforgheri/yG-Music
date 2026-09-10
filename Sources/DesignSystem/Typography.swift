import SwiftUI

/// Scala tipografica ricalcata su quella di Spotify.
/// Il font proprietario (Circular) non è utilizzabile: al suo posto viene usato
/// un grotesque geometrico libero con metriche molto vicine, con fallback di sistema.
enum Typography {

    /// Nome della famiglia inclusa nel bundle. Se il file non è presente si ricade sul font di sistema.
    private static let family = "Figtree"

    private static var isAvailable: Bool = {
        UIFont(name: "\(family)-Regular", size: 12) != nil
    }()

    private static func font(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        guard isAvailable else { return .system(size: size, weight: weight) }
        return .custom(postScriptName(for: weight), size: size)
    }

    private static func postScriptName(for weight: Font.Weight) -> String {
        switch weight {
        case .black: return "\(family)-Black"
        case .heavy: return "\(family)-ExtraBold"
        case .bold: return "\(family)-Bold"
        case .semibold: return "\(family)-SemiBold"
        case .medium: return "\(family)-Medium"
        case .light, .thin, .ultraLight: return "\(family)-Light"
        default: return "\(family)-Regular"
        }
    }

    /// Titolo grande delle intestazioni album/playlist quando il nome è corto.
    static let displayLarge = font(32, .black)
    /// Titolo delle intestazioni di dettaglio.
    static let display = font(26, .black)
    /// "Buonasera", titoli di pagina.
    static let title = font(24, .bold)
    /// Intestazione di una shelf ("Ascoltati di recente").
    static let sectionHeader = font(20, .bold)
    /// Titolo brano nelle righe di lista.
    static let rowTitle = font(16, .regular)
    /// Titolo card nelle shelf.
    static let cardTitle = font(14, .semibold)
    /// Sottotitolo card e riga secondaria delle liste.
    static let subtitle = font(13, .regular)
    /// Metadati minori (durata, contatori).
    static let caption = font(12, .regular)
    /// Testo dei pulsanti pillola.
    static let button = font(14, .bold)
    /// Etichette della tab bar.
    static let tabLabel = font(10, .medium)
}
