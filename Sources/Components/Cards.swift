import SwiftUI

/// Card quadrata delle liste orizzontali della Home: copertina, titolo, sottotitolo.
struct ShelfCard: View {

    let coverArt: String?
    let title: String
    var subtitle: String?
    var remoteURL: URL? = nil
    /// Quando è un artista, la foto viene risolta dalla cache dedicata.
    var artistId: String? = nil
    /// Lato della card; se manca lo decide il contenitore, altrimenti il tema.
    var size: CGFloat? = nil
    var isCircular: Bool = false
    var placeholderSymbol: String = "music.note"
    /// Sul Mac, l'album che il play al passaggio del mouse fa partire senza aprire la pagina.
    var playAlbumId: String? = nil

    @Environment(\.shelfCardSize) private var containerSize

    private var side: CGFloat { size ?? containerSize ?? Theme.Metric.shelfCard }

    var body: some View {
        VStack(alignment: isCircular ? .center : .leading, spacing: 8) {
            Group {
                if let artistId {
                    ArtistAvatar(artistId: artistId, size: side)
                } else {
                    Artwork(
                        coverArt: coverArt,
                        remoteURL: remoteURL,
                        size: side,
                        cornerRadius: Theme.Metric.artworkRadius,
                        isCircular: isCircular,
                        placeholderSymbol: placeholderSymbol
                    )
                }
            }
            .shadow(color: .black.opacity(0.4), radius: 6, y: 3)

            VStack(alignment: isCircular ? .center : .leading, spacing: 2) {
                Text(t(title))
                    .font(Typography.cardTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(isCircular ? 1 : 2)
                    .multilineTextAlignment(isCircular ? .center : .leading)

                if let subtitle, !subtitle.isEmpty {
                    Text(t(subtitle))
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(width: side, alignment: isCircular ? .center : .leading)
        }
        .frame(width: side)
        .desktopCard(side: side, playAlbumId: playAlbumId, title: title)
    }
}

extension View {
    /// Sul Mac la card si illumina al passaggio del mouse e, se è un album, mostra
    /// il play in basso a destra sulla copertina (`Card.svelte`, `html.desktop`).
    @ViewBuilder
    func desktopCard(side: CGFloat, playAlbumId: String? = nil, title: String = "") -> some View {
        if Platform.isDesktop {
            modifier(DesktopCardHover(side: side, playAlbumId: playAlbumId, title: title))
        } else {
            self
        }
    }
}

private struct DesktopCardHover: ViewModifier {

    let side: CGFloat
    let playAlbumId: String?
    let title: String

    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if isHovered, let playAlbumId {
                    CardPlayButton(albumId: playAlbumId, title: title)
                        .padding(.trailing, 8)
                        .padding(.top, side - 46 - 8)
                        .transition(.opacity.combined(with: .offset(y: 8)))
                }
            }
            // la card sborda di 12 punti nello spazio fra le card, come nella webapp
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(isHovered ? 0.07 : 0)))
            .onHover { isHovered = $0 }
            .padding(-12)
            .animation(.easeOut(duration: 0.2), value: isHovered)
    }
}

/// Esiste solo sotto il puntatore: così le card non seguono ogni battito del lettore.
private struct CardPlayButton: View {

    let albumId: String
    let title: String

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine

    var body: some View {
        Button {
            Task {
                let tracks = (try? await session.client?.album(id: albumId).tracks) ?? []
                guard !tracks.isEmpty else { return }
                player.play(songs: tracks, context: PlaybackContext(kind: .album, title: title, id: albumId))
            }
        } label: {
            Image(systemName: "play.fill")
                .font(Typography.system(18))
                .foregroundStyle(.black)
                .offset(x: 1.5)
                .frame(width: 46, height: 46)
                .background(Circle().fill(Theme.Color.accentBright))
                .shadow(color: .black.opacity(0.35), radius: 8, y: 8)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("Riproduci")
    }
}

/// Colonne dei riquadri in cima alla Home: due, quattro sul Mac quando la
/// colonna di mezzo supera gli 820 punti (`Home.svelte`, `.quick`).
func quickPickColumns(_ mainWidth: CGFloat) -> [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: 8), count: Platform.isDesktop && mainWidth >= 820 ? 4 : 2)
}

private struct ShelfCardSizeKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    /// Lato delle card deciso dal contenitore, come la griglia della Home.
    var shelfCardSize: CGFloat? {
        get { self[ShelfCardSizeKey.self] }
        set { self[ShelfCardSizeKey.self] = newValue }
    }
}

/// Intestazione di sezione con titolo e, quando serve, il collegamento "Mostra tutto".
struct SectionHeader<Trailing: View>: View {

    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t(title))
                    .font(Typography.sectionHeader)
                    .foregroundStyle(Theme.Color.textPrimary)
                if let subtitle {
                    Text(t(subtitle))
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
    }
}

/// Lista orizzontale di card, con margini che lasciano intravedere la card successiva.
struct Shelf<Item: Identifiable, Content: View>: View {

    let items: [Item]
    var spacing: CGFloat = Theme.Metric.cardSpacing
    /// Griglia di due colonne con i primi quattro elementi, al posto della fila che scorre.
    var asGrid: Bool = false
    @ViewBuilder var content: (Item) -> Content

    @Environment(\.desktopMainWidth) private var mainWidth
    /// Sul Mac, la prima card a sinistra: la fila si sfoglia con le frecce.
    @State private var first = 0
    @State private var isHovered = false

    /// Lato di una card nella griglia: due colonne fra i margini della pagina.
    static var gridCardSide: CGFloat {
        (UIScreen.main.bounds.width - Theme.Metric.screenPadding * 2 - Theme.Metric.cardSpacing) / 2
    }

    var body: some View {
        if Platform.isDesktop {
            desktopRow
        } else if asGrid {
            LazyVGrid(
                columns: [
                    GridItem(.fixed(Self.gridCardSide), spacing: spacing, alignment: .top),
                    GridItem(.fixed(Self.gridCardSide), alignment: .top)
                ],
                alignment: .leading,
                spacing: 18
            ) {
                ForEach(items.prefix(4)) { item in
                    content(item)
                }
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
            .environment(\.shelfCardSize, Self.gridCardSide)
        } else {
            row
        }
    }

    private var row: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing) {
                ForEach(items) { item in
                    content(item)
                }
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
        }
        .scrollClipDisabled()
    }

    /// Sul Mac la fila non scorre né con la rotella né col trackpad (la pagina
    /// resterebbe ferma): si sfoglia con le frecce che compaiono al passaggio,
    /// come Spotify desktop (`Shelf.svelte`).
    private var desktopRow: some View {
        let step = Theme.Metric.shelfCard + spacing
        let visible = max(1, Int((mainWidth - Theme.Metric.screenPadding * 2 + spacing) / step))
        let page = max(1, Int((mainWidth - 80) / step))
        let last = max(0, items.count - visible)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    ForEach(items) { item in
                        content(item)
                    }
                }
            }
            .contentMargins(.horizontal, Theme.Metric.screenPadding, for: .scrollContent)
            .scrollClipDisabled()
            .scrollDisabled(true)
            .overlay(alignment: .topLeading) {
                if first > 0 {
                    arrow("chevron.left", label: "Indietro") { turn(to: max(0, min(first, last) - page), proxy) }
                }
            }
            .overlay(alignment: .topTrailing) {
                if first < last {
                    arrow("chevron.right", label: "Avanti") { turn(to: min(last, first + page), proxy) }
                }
            }
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.15), value: isHovered)
        }
    }

    private func turn(to index: Int, _ proxy: ScrollViewProxy) {
        guard items.indices.contains(index) else { return }
        first = index
        withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(items[index].id, anchor: .leading) }
    }

    private func arrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.system(14, .bold))
                .foregroundStyle(Theme.Color.textPrimary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.black.opacity(0.72)))
        }
        .buttonStyle(PressableButtonStyle())
        .padding(.horizontal, 8)
        .padding(.top, Theme.Metric.shelfCard / 2 - 4)
        .opacity(isHovered ? 1 : 0)
        .accessibilityLabel(t(label))
    }
}

/// Pulsante circolare grande d'accento delle intestazioni album, playlist e artista.
struct PrimaryPlayButton: View {

    var isPlaying: Bool
    var size: CGFloat = Theme.Metric.headerPlayButton
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Theme.Color.accentBright)
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(Typography.system(size * 0.42))
                    .foregroundStyle(Theme.Color.onAccent)
                    // Il triangolo del play è otticamente più a destra: si compensa.
                    .offset(x: isPlaying ? 0 : size * 0.03)
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(isPlaying ? "Metti in pausa" : "Riproduci")
    }
}

/// Pulsante di sola icona, usato nelle barre di intestazione e nei controlli secondari.
struct IconButton: View {

    let systemName: String
    var size: CGFloat = 22
    var tint: Color = Theme.Color.textSecondary
    var accessibilityText: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(Typography.system(size))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(t(accessibilityText))
    }
}

/// Rimpicciolimento alla pressione, comune a tutti i controlli.
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .desktopCursor(.hand)
    }
}

/// Pillola con bordo usata per "Segui" e per i filtri della libreria.
struct PillButton: View {

    let title: String
    var isActive: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(t(title))
                .font(Typography.button)
                .foregroundStyle(isActive ? Theme.Color.onAccent : Theme.Color.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(isActive ? Theme.Color.accent : Color.clear)
                        .overlay(
                            Capsule().strokeBorder(
                                isActive ? Color.clear : Theme.Color.textPrimary.opacity(0.6),
                                lineWidth: 1
                            )
                        )
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }
}

/// Chip dei filtri in cima alla libreria: pieno d'accento quando selezionato.
struct FilterChip: View {

    let title: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(t(title))
                .font(Typography.subtitle)
                .foregroundStyle(isSelected ? Theme.Color.onAccent : Theme.Color.textPrimary)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(isSelected ? Theme.Color.accent : Theme.Color.surfaceHighlight)
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }
}
