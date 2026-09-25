import SwiftUI

/// Scala tipografica dell'app. La famiglia viene dal tema: `jakarta` usa il
/// grotesque geometrico incluso nel bundle (con ricaduta sul carattere di
/// sistema), le altre sono le varianti del carattere di sistema.
enum Typography {

    /// Nome della famiglia inclusa nel bundle. Se il file non è presente si
    /// ricade sul carattere di sistema.
    private static let family = "PlusJakartaSans"

    private static var isAvailable: Bool = {
        UIFont(name: "\(family)-Regular", size: 12) != nil
    }()

    /// Carattere del tema per i testi della scala tipografica.
    static func font(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        guard Theme.spec.font == .jakarta, isAvailable else { return system(size, weight) }
        return .custom(postScriptName(for: weight), size: size)
    }

    /// Da usare al posto di `.system(size:weight:)` nelle viste: con il
    /// carattere incluso resta quello di sistema, come nel disegno originale;
    /// con le altre famiglie segue il tema, simboli compresi.
    static func system(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: design)
    }

    /// Il carattere del tema in grassetto per UIKit (titoli della barra di navigazione).
    static func uiBoldFont(_ size: CGFloat) -> UIFont {
        if Theme.spec.font == .jakarta, let font = UIFont(name: "\(family)-Bold", size: size) {
            return font
        }
        let font = UIFont.systemFont(ofSize: size, weight: .bold)
        guard let descriptor = font.fontDescriptor.withDesign(uiDesign) else { return font }
        return UIFont(descriptor: descriptor, size: size)
    }

    private static var design: Font.Design {
        switch Theme.spec.font {
        case .jakarta, .system: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }

    private static var uiDesign: UIFontDescriptor.SystemDesign {
        switch Theme.spec.font {
        case .jakarta, .system: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }

    private static func postScriptName(for weight: Font.Weight) -> String {
        switch weight {
        case .black, .heavy: return "\(family)-ExtraBold"
        case .bold: return "\(family)-Bold"
        case .semibold: return "\(family)-SemiBold"
        case .medium: return "\(family)-Medium"
        case .light, .thin, .ultraLight: return "\(family)-Light"
        default: return "\(family)-Regular"
        }
    }

    /// Titolo grande della schermata di accesso.
    static var displayLarge: Font { font(28, .bold) }
    /// Titolo delle intestazioni di album e playlist.
    static var display: Font { font(24, .bold) }
    /// "Buonasera", titoli di pagina.
    static var title: Font { font(22, .bold) }
    /// Intestazione di una shelf ("Ascoltati di recente").
    static var sectionHeader: Font { font(18, .bold) }
    /// Titolo brano nelle righe di lista.
    static var rowTitle: Font { font(16, .regular) }
    /// Titolo card nelle shelf.
    static var cardTitle: Font { font(14, .semibold) }
    /// Sottotitolo card e riga secondaria delle liste.
    static var subtitle: Font { font(13, .regular) }
    /// Metadati minori (durata, contatori).
    static var caption: Font { font(11.5, .regular) }
    /// Testo dei pulsanti pillola.
    static var button: Font { font(13, .bold) }
    /// Etichette della tab bar.
    static var tabLabel: Font { font(10, .medium) }
}
