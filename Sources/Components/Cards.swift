import SwiftUI

/// Card quadrata delle liste orizzontali della Home: copertina, titolo, sottotitolo.
struct ShelfCard: View {

    let coverArt: String?
    let title: String
    var subtitle: String?
    var remoteURL: URL? = nil
    /// Quando è un artista, la foto viene risolta dalla cache dedicata.
    var artistId: String? = nil
    var size: CGFloat = Theme.Metric.shelfCard
    var isCircular: Bool = false
    var placeholderSymbol: String = "music.note"

    var body: some View {
        VStack(alignment: isCircular ? .center : .leading, spacing: 8) {
            Group {
                if let artistId {
                    ArtistAvatar(artistId: artistId, size: size)
                } else {
                    Artwork(
                        coverArt: coverArt,
                        remoteURL: remoteURL,
                        size: size,
                        cornerRadius: Theme.Metric.artworkRadius,
                        isCircular: isCircular,
                        placeholderSymbol: placeholderSymbol
                    )
                }
            }
            .shadow(color: .black.opacity(0.4), radius: 6, y: 3)

            VStack(alignment: isCircular ? .center : .leading, spacing: 2) {
                Text(title)
                    .font(Typography.cardTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(isCircular ? 1 : 2)
                    .multilineTextAlignment(isCircular ? .center : .leading)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(width: size, alignment: isCircular ? .center : .leading)
        }
        .frame(width: size)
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
                Text(title)
                    .font(Typography.sectionHeader)
                    .foregroundStyle(Theme.Color.textPrimary)
                if let subtitle {
                    Text(subtitle)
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
    @ViewBuilder var content: (Item) -> Content

    var body: some View {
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
}

/// Pulsante circolare verde grande delle intestazioni album, playlist e artista.
struct PrimaryPlayButton: View {

    var isPlaying: Bool
    var size: CGFloat = Theme.Metric.headerPlayButton
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.impact()
            action()
        } label: {
            ZStack {
                Circle().fill(Theme.Color.accentBright)
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(.black)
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
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(accessibilityText)
    }
}

/// Rimpicciolimento alla pressione, come tutti i controlli di Spotify.
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Pillola con bordo usata per "Segui" e per i filtri della libreria.
struct PillButton: View {

    let title: String
    var isActive: Bool = false
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
                .font(Typography.button)
                .foregroundStyle(isActive ? .black : Theme.Color.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(isActive ? Theme.Color.accent : Color.clear)
                        .overlay(
                            Capsule().strokeBorder(
                                isActive ? Color.clear : Color.white.opacity(0.6),
                                lineWidth: 1
                            )
                        )
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }
}

/// Chip dei filtri in cima alla libreria: pieno verde quando selezionato.
struct FilterChip: View {

    let title: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.change()
            action()
        } label: {
            Text(title)
                .font(Typography.subtitle)
                .foregroundStyle(isSelected ? .black : Theme.Color.textPrimary)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(isSelected ? Theme.Color.accent : Theme.Color.surfaceHighlight)
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }
}
