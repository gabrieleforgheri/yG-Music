import SwiftUI

/// Riga di un brano. Il contesto decide cosa compare a sinistra:
/// nella lista tracce di un album non c'è nulla (né numero né copertina),
/// nei "Popolari" di un artista c'è la posizione più la copertina,
/// altrove la copertina.
struct SongRow: View {

    enum Style: Equatable {
        /// Lista tracce di un album: solo titolo e artista, allineati al margine.
        case plain
        /// Popolari di un artista: numero di posizione e copertina.
        case ranked(Int)
        /// Playlist, preferiti, risultati di ricerca: copertina a sinistra.
        case artwork
        /// Coda di riproduzione: copertina, e maniglia di riordino dal contenitore.
        case queue
    }

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var library: LibraryStore

    let song: Song
    var style: Style = .artwork
    /// Vero quando la riga è il brano in riproduzione: titolo verde e indicatore.
    var isCurrent: Bool = false
    var showsMenu: Bool = true
    /// Mostra il segno di salvataggio a destra, come nelle liste di un album.
    var showsSaveButton: Bool = false
    var onTap: () -> Void
    var onMenu: (() -> Void)? = nil
    /// Chiamata quando si tocca il segno di salvataggio su un brano già salvato.
    var onSavedTapped: ((Song) -> Void)? = nil

    var body: some View {
        HStack(spacing: style == .plain ? 0 : 12) {
            leading

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    // Nelle liste senza copertina l'indicatore va davanti al titolo,
                    // come nell'originale.
                    if isCurrent, player.isPlaying, style == .plain {
                        PlayingIndicator()
                    }
                    Text(song.title)
                        .font(Typography.rowTitle)
                        .foregroundStyle(isCurrent ? Theme.Color.accent : Theme.Color.textPrimary)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    // Piccoli segni verdi: brano scaricato e brano fra i preferiti,
                    // così si riconoscono a colpo d'occhio dentro una lista.
                    if downloads.isDownloaded(song) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.Color.accent)
                            .accessibilityLabel("Scaricato")
                    }
                    if library.isLiked(song), !showsSaveButton {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.Color.accent)
                            .accessibilityLabel("Fra i tuoi preferiti")
                    }
                    Text(secondaryLine)
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if showsSaveButton {
                Button {
                    if library.isLiked(song) {
                        // Un brano già salvato apre l'elenco delle playlist che lo contengono.
                        onSavedTapped?(song)
                    } else {
                        library.toggleLike(song: song)
                    }
                } label: {
                    Image(systemName: library.isLiked(song) ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 21))
                        .foregroundStyle(library.isLiked(song) ? Theme.Color.accent : Theme.Color.textSecondary)
                        .frame(width: 34, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(library.isLiked(song) ? "Salvato: mostra le playlist" : "Aggiungi ai brani che ti piacciono")
            }

            if showsMenu {
                Button {
                    onMenu?()
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Altre opzioni per \(song.title)")
            }
        }
        .padding(.vertical, verticalPadding)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    /// Le righe con la posizione stanno più strette: nella pagina artista
    /// altrimenti le copertine risultano troppo distanziate.
    private var verticalPadding: CGFloat {
        switch style {
        case .plain: return 7
        case .ranked: return 4
        case .artwork, .queue: return Theme.Metric.rowVerticalPadding
        }
    }

    @ViewBuilder
    private var leading: some View {
        switch style {
        case .plain:
            EmptyView()
        case .ranked(let position):
            HStack(spacing: 10) {
                Text("\(position)")
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(width: 14, alignment: .center)
                    .monospacedDigit()
                Artwork(coverArt: song.coverArt, size: 40)
            }
        case .artwork, .queue:
            Artwork(coverArt: song.coverArt, size: Theme.Metric.rowArtwork)
        }
    }

    /// Sotto il titolo: l'artista, e nelle liste miste anche l'album.
    private var secondaryLine: String {
        let artist = song.artist ?? ""
        switch style {
        case .plain, .queue:
            return artist
        case .ranked, .artwork:
            guard let album = song.album, !album.isEmpty, album != song.title else { return artist }
            return artist.isEmpty ? album : "\(artist) • \(album)"
        }
    }
}

/// Le tre barrette animate che segnano il brano in riproduzione.
struct PlayingIndicator: View {

    @State private var phase: CGFloat = 0

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(Theme.Color.accent)
                    .frame(width: 2.5, height: height(for: index))
            }
        }
        .frame(width: 14, height: 14, alignment: .bottom)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
        .accessibilityHidden(true)
    }

    private func height(for index: Int) -> CGFloat {
        // Sfasate fra loro, così non pulsano all'unisono.
        let bases: [CGFloat] = [4, 12, 7]
        let peaks: [CGFloat] = [13, 5, 14]
        return bases[index] + (peaks[index] - bases[index]) * phase
    }
}
