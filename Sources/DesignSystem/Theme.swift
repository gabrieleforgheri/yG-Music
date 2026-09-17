import SwiftUI

/// Token di design ricavati misurando l'interfaccia Spotify su iPhone (larghezza 393pt).
/// Nessun asset proprietario: solo valori numerici e colori ricostruiti.
enum Theme {

    // MARK: - Colori

    enum Color {
        /// Sfondo base delle schermate.
        static let base = SwiftUI.Color(hex: 0x121212)
        /// Sfondo del contenitore sotto la piega (liste, sezioni).
        static let surface = SwiftUI.Color(hex: 0x181818)
        /// Card elevate / stati premuti.
        static let surfaceHighlight = SwiftUI.Color(hex: 0x242424)
        /// Chip e campi di ricerca sopra fondo scuro.
        static let field = SwiftUI.Color(hex: 0x2A2A2A)
        /// Nero pieno: usato solo dove serve davvero (ricerca a fuoco, testi).
        static let black = SwiftUI.Color.black
        /// Fondo della barra inferiore: lo stesso grigio delle pagine, così la
        /// sfumatura sopra di essa non si stacca dal contenuto.
        static let tabBar = base
        /// Fondo del contenuto della libreria: appena più scuro del piano
        /// che porta titolo e filtri, così lo stacco fra i due si vede.
        static let libraryContent = SwiftUI.Color(hex: 0x0B0B0B)
        /// Simbolo dentro i pulsanti chiari: quasi nero, non nero pieno.
        static let onLight = SwiftUI.Color(hex: 0x121212)
        /// Fondo delle tendine che salgono dal basso.
        static let sheet = SwiftUI.Color(hex: 0x1F1F1F)

        /// Verde brand: pulsante play, indicatori attivi.
        static let accent = SwiftUI.Color(hex: 0x1DB954)
        /// Verde più luminoso usato sui pulsanti pieni grandi.
        static let accentBright = SwiftUI.Color(hex: 0x1ED760)

        static let textPrimary = SwiftUI.Color.white
        static let textSecondary = SwiftUI.Color(hex: 0xB3B3B3)
        static let textTertiary = SwiftUI.Color(hex: 0x6A6A6A)

        /// Riempimento placeholder per copertine mancanti.
        static let artworkPlaceholder = SwiftUI.Color(hex: 0x282828)
        /// Separatori sottili.
        static let divider = SwiftUI.Color.white.opacity(0.08)
        /// Traccia della barra di avanzamento.
        static let track = SwiftUI.Color.white.opacity(0.30)
    }

    // MARK: - Metriche

    enum Metric {
        /// Margine orizzontale standard delle schermate.
        static let screenPadding: CGFloat = 16
        /// Spaziatura verticale tra due sezioni ("shelf") della Home.
        static let sectionSpacing: CGFloat = 24
        /// Spaziatura tra card dentro una shelf orizzontale.
        static let cardSpacing: CGFloat = 14

        /// Lato della card quadrata nelle shelf orizzontali della Home.
        static let shelfCard: CGFloat = 146
        /// Lato della copertina nelle righe di lista (ricerca, tracce, libreria).
        static let rowArtwork: CGFloat = 48
        /// Spaziatura verticale di una riga brano.
        static let rowVerticalPadding: CGFloat = 7
        /// Lato della copertina nella griglia 2 colonne in cima alla Home.
        static let quickPickArtwork: CGFloat = 52

        /// Altezza della barra mini player.
        static let miniPlayerHeight: CGFloat = 56
        /// Rientro laterale della mini player rispetto ai bordi schermo.
        static let miniPlayerInset: CGFloat = 8
        /// Altezza della tab bar senza safe area.
        static let tabBarHeight: CGFloat = 49

        /// Raggio di curvatura delle copertine album.
        static let artworkRadius: CGFloat = 4
        /// Raggio delle card e dei contenitori.
        static let cardRadius: CGFloat = 8
        /// Raggio della mini player.
        static let miniPlayerRadius: CGFloat = 6
        /// Raggio degli angoli superiori delle tendine.
        static let sheetRadius: CGFloat = 16

        /// Diametro del pulsante play circolare nelle intestazioni album/playlist.
        static let headerPlayButton: CGFloat = 52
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
