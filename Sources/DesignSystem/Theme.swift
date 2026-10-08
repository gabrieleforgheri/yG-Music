import SwiftUI

/// Token di design dell'interfaccia. Colori e misure vengono dal tema attivo
/// (`ThemeSpec`), così un file JSON importato cambia la veste senza toccare le viste.
enum Theme {

    /// Tema attivo: vedi `ThemeSpec` e `ThemeStore`.
    static var spec: ThemeSpec { ThemeStore.current }
    static var layout: ThemeSpec.Layout { spec.layout }
    static var scheme: ColorScheme { spec.scheme == .light ? .light : .dark }

    // MARK: - Colori

    enum Color {
        /// Sfondo base delle schermate.
        static var base: SwiftUI.Color { spec.color(.base) }
        /// Sfondo del contenitore sotto la piega (liste, sezioni).
        static var surface: SwiftUI.Color { spec.color(.surface) }
        /// Card elevate / stati premuti.
        static var surfaceHighlight: SwiftUI.Color { spec.color(.surfaceHighlight) }
        /// Chip e campi di ricerca sopra il fondo.
        static var field: SwiftUI.Color { spec.color(.field) }
        /// Fondo più profondo: avvio, ricerca a fuoco.
        static var black: SwiftUI.Color { spec.color(.black) }
        /// Fondo del contenuto della libreria: appena più scuro del piano
        /// che porta titolo e filtri, così lo stacco fra i due si vede.
        static var libraryContent: SwiftUI.Color { spec.color(.libraryContent) }
        /// Simbolo dentro un pulsante pieno del colore del testo principale.
        static var onLight: SwiftUI.Color { spec.color(.onLight) }
        /// Fondo delle tendine che salgono dal basso.
        static var sheet: SwiftUI.Color { spec.color(.sheet) }

        /// Colore d'accento: pulsante play, indicatori attivi.
        static var accent: SwiftUI.Color { spec.color(.accent) }
        /// Accento più luminoso usato sui pulsanti pieni grandi.
        static var accentBright: SwiftUI.Color { spec.color(.accentBright) }
        /// Testo sopra un fondo d'accento (chip scelti, pulsanti pieni).
        static var onAccent: SwiftUI.Color { spec.color(.onAccent) }

        static var textPrimary: SwiftUI.Color { spec.color(.textPrimary) }
        static var textSecondary: SwiftUI.Color { spec.color(.textSecondary) }
        static var textTertiary: SwiftUI.Color { spec.color(.textTertiary) }

        /// Riempimento placeholder per copertine mancanti.
        static var artworkPlaceholder: SwiftUI.Color { spec.color(.artworkPlaceholder) }
        /// Separatori sottili.
        static var divider: SwiftUI.Color { spec.color(.divider) }
        /// Traccia della barra di avanzamento.
        static var track: SwiftUI.Color { spec.color(.track) }

        /// Testo e simboli del lettore: bianchi sopra la tinta della copertina,
        /// quelli del tema quando il lettore ha il fondo della pagina.
        static var playerInk: SwiftUI.Color {
            layout.playerBackground == .solid ? textPrimary : .white
        }
        /// Simbolo dentro il pulsante pieno del lettore, che ha il colore di `playerInk`.
        static var playerOnInk: SwiftUI.Color {
            layout.playerBackground == .solid ? base : SwiftUI.Color(hex: 0x121212)
        }

        /// Errori e azioni distruttive.
        static var error: SwiftUI.Color { spec.color(.error) }
        /// Tinta dei brani preferiti (intestazione e riquadro), dal lato scuro al chiaro.
        static var likedTint: SwiftUI.Color { spec.color(.likedTint) }
        static var likedTintLight: SwiftUI.Color { spec.color(.likedTintLight) }
    }

    // MARK: - Metriche

    enum Metric {
        /// Margine orizzontale standard delle schermate.
        static var screenPadding: CGFloat { spec.metric(.screenPadding) }
        /// Spaziatura verticale tra due sezioni ("shelf") della Home.
        static var sectionSpacing: CGFloat { spec.metric(.sectionSpacing) }
        /// Spaziatura tra card dentro una shelf orizzontale.
        static var cardSpacing: CGFloat { spec.metric(.cardSpacing) }

        /// Lato della card quadrata nelle shelf orizzontali della Home.
        static var shelfCard: CGFloat { spec.metric(.shelfCard) }
        /// Lato della copertina nelle righe di lista (ricerca, tracce, libreria).
        static var rowArtwork: CGFloat { spec.metric(.rowArtwork) }
        /// Spaziatura verticale di una riga brano.
        static var rowVerticalPadding: CGFloat { spec.metric(.rowVerticalPadding) }
        /// Lato della copertina nella griglia 2 colonne in cima alla Home.
        static var quickPickArtwork: CGFloat { spec.metric(.quickPickArtwork) }

        /// Altezza della barra mini player.
        static var miniPlayerHeight: CGFloat { spec.metric(.miniPlayerHeight) }
        /// Rientro laterale della mini player rispetto ai bordi schermo.
        static var miniPlayerInset: CGFloat { spec.metric(.miniPlayerInset) }
        /// Altezza della tab bar senza safe area.
        static var tabBarHeight: CGFloat { spec.metric(.tabBarHeight) }

        /// Raggio di curvatura delle copertine album.
        static var artworkRadius: CGFloat { spec.metric(.artworkRadius) }
        /// Raggio delle card e dei contenitori.
        static var cardRadius: CGFloat { spec.metric(.cardRadius) }
        /// Raggio della mini player.
        static var miniPlayerRadius: CGFloat { spec.metric(.miniPlayerRadius) }
        /// Raggio degli angoli superiori delle tendine.
        static var sheetRadius: CGFloat { spec.metric(.sheetRadius) }

        /// Diametro del pulsante play circolare nelle intestazioni album/playlist.
        static var headerPlayButton: CGFloat { spec.metric(.headerPlayButton) }
    }

    // MARK: - Animazioni

    enum Motion {
        /// Transizione standard tra stati di un controllo.
        static let control = SwiftUI.Animation.easeOut(duration: 0.18)
        /// Apertura/chiusura del Now Playing a schermo intero.
        static let sheet = SwiftUI.Animation.spring(response: 0.42, dampingFraction: 0.86)
        /// Comparsa di contenuto caricato.
        static let content = SwiftUI.Animation.easeOut(duration: 0.25)
    }
}

extension Color {
    /// Nero o bianco, quello che si legge meglio sopra un colore (`0xRRGGBB`).
    static func readable(onHex hex: UInt32) -> Color {
        let r = Double((hex >> 16) & 0xFF), g = Double((hex >> 8) & 0xFF), b = Double(hex & 0xFF)
        return (0.299 * r + 0.587 * g + 0.114 * b) > 150 ? .black : .white
    }

    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
