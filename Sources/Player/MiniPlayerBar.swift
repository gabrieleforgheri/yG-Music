import SwiftUI

/// Barra compatta sopra la barra inferiore: copertina, titolo, artista,
/// scelta del dispositivo, salvataggio e play/pausa, con il filo di
/// avanzamento in basso. Il fondo prende la tinta della copertina.
struct MiniPlayerBar: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore

    var onTap: () -> Void

    @State private var tint: Color = Theme.Color.surfaceHighlight
    /// Trascinare verso l'alto apre la riproduzione a schermo intero.
    @State private var dragOffset: CGFloat = 0

    private var song: Song? { player.currentSong }

    var body: some View {
        Group {
            if let song {
                content(for: song)
                    .task(id: song.id) { await refreshTint(for: song) }
            }
        }
    }

    private func content(for song: Song) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Artwork(coverArt: song.coverArt, size: 40, cornerRadius: 4)

                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                    if let artist = song.artist, !artist.isEmpty {
                        Text(artist)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.Color.textPrimary.opacity(0.7))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                // Uscita audio: il selettore è quello di sistema.
                AirPlayRouteButton(tint: UIColor(Theme.Color.textPrimary))
                    .frame(width: 30, height: 30)
                    .accessibilityLabel("Scegli dispositivo di riproduzione")

                Button {
                    library.toggleLike(song: song)
                } label: {
                    Image(systemName: library.isLiked(song) ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 22))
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
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "Metti in pausa" : "Riproduci")
            }
            .padding(.horizontal, 8)
            .frame(height: Theme.Metric.miniPlayerHeight)

            // Avanzamento: filo chiaro su traccia scura, rientrato agli estremi.
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.35))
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
                .fill(tint)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Metric.miniPlayerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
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
        .animation(.easeInOut(duration: 0.4), value: tint)
        .accessibilityElement(children: .contain)
        .accessibilityHint("Tocca per aprire la schermata di riproduzione")
    }

    /// La barra si tinge del colore della copertina, scurito perché il testo
    /// bianco resti leggibile.
    private func refreshTint(for song: Song) async {
        guard let client = session.client else { return }
        var resolved = DominantColorCache.shared.cached(for: song.coverArt)
        if resolved == nil {
            resolved = await DominantColorCache.shared.resolve(
                key: song.coverArt,
                url: client.coverArtURL(song.coverArt, size: 120)
            )
        }
        guard let resolved else {
            tint = Theme.Color.surfaceHighlight
            return
        }
        tint = Self.darkened(resolved)
    }

    /// Porta la tinta a una luminosità da barra: nell'originale il mini player
    /// è più scuro dell'intestazione da cui prende il colore.
    private static func darkened(_ color: Color) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(UIColor(
            hue: hue,
            saturation: min(saturation, 0.75),
            brightness: min(brightness * 0.52, 0.28),
            alpha: 1
        ))
    }
}
