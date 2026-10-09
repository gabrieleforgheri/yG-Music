import SwiftUI

/// La testata di album, playlist e mix. Sul telefono la copertina sta sopra e
/// il titolo sotto; sul Mac, come Spotify desktop (webapp `Hero.svelte`), la
/// copertina sta a sinistra e il titolo grande accanto, allineati in basso.
struct HeroStack<Art: View, Info: View>: View {

    /// Spazio sopra la testata sul Mac: quello della barra con la freccia indietro.
    var top: CGFloat = 72
    @ViewBuilder var art: () -> Art
    @ViewBuilder var info: () -> Info

    var body: some View {
        if Platform.isDesktop {
            HStack(alignment: .bottom, spacing: 24) {
                art()
                info().frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, top)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        } else {
            art()
            info()
        }
    }
}

enum Hero {
    /// Lato della copertina: sul telefono una parte dello schermo, sul Mac il 22%
    /// della colonna di mezzo, fra 128 e 232 punti.
    static func artSize(_ phoneMax: CGFloat, _ phoneFraction: CGFloat, _ mainWidth: CGFloat) -> CGFloat {
        if Platform.isDesktop { return min(232, max(128, mainWidth * 0.22)) }
        return min(phoneMax, UIScreen.main.bounds.width * phoneFraction)
    }

    /// Il titolo sul Mac si stringe con la larghezza della colonna e con la sua
    /// lunghezza, come in Spotify: `clamp(32px, 110cqi / caratteri, 96px)`.
    static func titleFont(_ title: String, _ mainWidth: CGFloat) -> Font {
        guard Platform.isDesktop else { return Typography.display }
        let size = min(96, max(32, 1.1 * mainWidth / CGFloat(max(6, title.count))))
        return Typography.font(size.rounded(), .heavy)
    }
}

extension View {
    /// La cornice della copertina in testata: centrata e alta quanto serve sul
    /// telefono, quadrata e ferma sul Mac.
    @ViewBuilder
    func heroArtFrame(_ size: CGFloat, top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        if Platform.isDesktop {
            frame(width: size, height: size)
        } else {
            frame(maxWidth: .infinity)
                .frame(height: size)
                .padding(.top, top)
                .padding(.bottom, bottom)
        }
    }

    /// I margini del blocco col titolo: sul Mac li dà la testata.
    @ViewBuilder
    func heroInfoPadding(bottom: CGFloat) -> some View {
        if Platform.isDesktop {
            self
        } else {
            padding(.horizontal, Theme.Metric.screenPadding).padding(.bottom, bottom)
        }
    }
}
