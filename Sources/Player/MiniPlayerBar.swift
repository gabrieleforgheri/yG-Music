import SwiftUI

/// Barra compatta sopra la tab bar: copertina, titolo, artista, cuore, play/pausa,
/// e la sottile barra di avanzamento in basso.
struct MiniPlayerBar: View {

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore

    var onTap: () -> Void

    /// Trascinare verso l'alto apre il Now Playing, come nell'originale.
    @State private var dragOffset: CGFloat = 0

    private var song: Song? { player.currentSong }

    var body: some View {
        Group {
            if let song {
                content(for: song)
            }
        }
    }

    private func content(for song: Song) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Artwork(coverArt: song.coverArt, size: 40, cornerRadius: 4)

                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                    if let artist = song.artist, !artist.isEmpty {
                        Text(artist)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.Color.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    library.toggleLike(song: song)
                } label: {
                    Image(systemName: library.isLiked(song) ? "heart.fill" : "heart")
                        .font(.system(size: 19))
                        .foregroundStyle(library.isLiked(song) ? Theme.Color.accent : Theme.Color.textPrimary)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(library.isLiked(song) ? "Rimuovi dai brani che ti piacciono" : "Aggiungi ai brani che ti piacciono")

                Button {
                    player.togglePlayPause()
                } label: {
                    Group {
                        if player.isBuffering {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(Theme.Color.textPrimary)
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(Theme.Color.textPrimary)
                        }
                    }
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "Metti in pausa" : "Riproduci")
            }
            .padding(.horizontal, 8)
            .frame(height: Theme.Metric.miniPlayerHeight)

            // Avanzamento: filo bianco su traccia grigia, agli estremi rientrato di 8pt.
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25))
                    Capsule()
                        .fill(Theme.Color.textPrimary)
                        .frame(width: max(0, proxy.size.width * player.progress))
                }
            }
            .frame(height: 2)
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.Metric.miniPlayerRadius, style: .continuous)
                .fill(Theme.Color.surfaceHighlight)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .offset(y: dragOffset)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    dragOffset = min(0, value.translation.height) * 0.35
                }
                .onEnded { value in
                    dragOffset = 0
                    if value.translation.height < -40 { onTap() }
                }
        )
        .animation(Theme.Motion.control, value: dragOffset)
        .accessibilityElement(children: .contain)
        .accessibilityHint("Tocca per aprire la schermata di riproduzione")
    }
}
