import SwiftUI

/// Pagina di un mix generato in locale. La struttura è quella di una playlist,
/// ma i brani vengono composti al momento a partire dalla sorgente del mix.
struct MixView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    let mix: Mix

    @State private var songs: [Song] = []
    @State private var isLoading = true
    @State private var scrollOffset: CGFloat = 0
    @State private var songMenuTarget: Song?
    @State private var isSaving = false
    /// Il mix di Ruscello com'è sul server (titolo, artisti), dopo il caricamento.
    @State private var card: RuscelloMix?
    @EnvironmentObject private var navigator: Navigator

    @Environment(\.desktopMainWidth) private var mainWidth
    private var artworkSize: CGFloat { Hero.artSize(200, 1, mainWidth) }
    private var tint: Color { Color(hex: mix.tintHex) }

    private var isPlayingThisMix: Bool {
        player.isPlaying && player.context.kind == .mix && player.context.id == mix.id
    }

    var body: some View {
        ZStack(alignment: .top) {
            DetailBackground(tint: tint, scrollOffset: scrollOffset)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HeroStack { header } info: { titleBlock }
                        .onRightClick { if let card { navigator.contextTarget = .mix(card) } }
                    actionRow
                    trackList
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)

            CollapsingNavBar(
                title: mix.title,
                progress: min(1, max(0, (scrollOffset - artworkSize * 0.55) / 60)),
                tint: tint,
                onBack: { dismiss() },
                trailing: { EmptyView() }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .slideUpSheet(item: $songMenuTarget, heightRatio: 0.62) { SongActionSheet(song: $0) }
    }

    private var header: some View {
        let shrink = Platform.isDesktop ? 0 : min(1, max(0, scrollOffset / (artworkSize * 1.2)))
        let size = artworkSize * (1 - shrink * 0.35)

        return MixArtwork(mix: mix, size: size)
        .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
        .opacity(1 - shrink)
        .heroArtFrame(artworkSize, top: 96, bottom: 18)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(mix.title)
                .font(Hero.titleFont(mix.title, mainWidth))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Text(t(mix.subtitle))
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(2)

            if isRuscelloMix {
                Text("yG Music")
                    .font(Typography.system(13, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
            }

            if !songs.isEmpty {
                Text(summary)
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
        .heroInfoPadding(bottom: 14)
    }

    private var isRuscelloMix: Bool {
        if case .ruscello = mix.source { return true }
        return false
    }

    /// "N brani • 1 h 2 min", come le playlist.
    private var summary: String {
        let seconds = songs.reduce(0) { $0 + ($1.duration ?? 0) }
        return tCount(songs.count, one: "1 brano", many: "%lld brani") + " • " + AlbumView.formatTotalDuration(seconds)
    }

    /// Per i mix di Ruscello: salva nella libreria e menu, come le playlist della webapp.
    private var ruscelloActions: some View {
        HStack(spacing: 20) {
            if let card {
                let saved = library.isSaved(mix: card.id)
                Button {
                    library.toggleSave(mix: card)
                } label: {
                    Image(systemName: saved ? "checkmark.circle.fill" : "plus.circle")
                        .font(Typography.system(24))
                        .foregroundStyle(saved ? Theme.Color.accent : Theme.Color.textSecondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel(saved ? "Rimuovi dalla libreria" : "Aggiungi alla libreria")

                Button {
                    navigator.contextTarget = .mix(card)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(Typography.system(20, .bold))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("Altre opzioni")
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 20) {
          if isRuscelloMix {
            ruscelloActions
          } else {
            // Un mix è ricalcolato ogni volta: salvarlo lo congela in una playlist vera.
            Button {
                saveAsPlaylist()
            } label: {
                Group {
                    if isSaving {
                        ProgressView().tint(Theme.Color.textSecondary).scaleEffect(0.8)
                    } else {
                        Image(systemName: "plus.circle")
                            .font(Typography.system(24))
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
                .frame(width: 28, height: 28)
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(songs.isEmpty || isSaving)
            .accessibilityLabel("Salva il mix come playlist")

            Button {
                Task { await load(forceRefresh: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(Typography.system(20))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Rigenera il mix")
          }

            Spacer()

            Button {
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(Typography.system(22))
                    .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            PrimaryPlayButton(isPlaying: isPlayingThisMix) {
                if isPlayingThisMix {
                    player.pause()
                } else if player.shuffleEnabled {
                    player.playShuffled(songs: songs, context: context)
                } else {
                    player.play(songs: songs, startAt: 0, context: context)
                }
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 16)
    }

    private var context: PlaybackContext {
        PlaybackContext(kind: .mix, title: mix.title, id: mix.id)
    }

    private var trackList: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                SongRow(
                    song: song,
                    isCurrent: player.currentSong?.id == song.id,
                    onTap: { player.play(songs: songs, startAt: index, context: context) },
                    onMenu: { songMenuTarget = song },
                    index: index,
                    select: SongSelect(list: "mix:" + (context.id ?? ""), row: index, songs: { songs })
                )
                .padding(.horizontal, Theme.Metric.screenPadding)
                .swipeToQueue(song)
            }

            if isLoading {
                ProgressView()
                    .tint(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else if songs.isEmpty, mix.id.hasPrefix("mx-top-") {
                // una classifica mai aperta prima: il server la sta ancora costruendo
                EmptyStateView(symbol: "chart.bar", title: "Classifica non ancora disponibile", message: "Riprova fra poco.")
                    .padding(.top, 40)
            } else if songs.isEmpty {
                EmptyStateView(
                    symbol: "sparkles",
                    title: "Non è stato possibile comporre questo mix",
                    message: "La libreria non ha abbastanza brani per questa selezione."
                )
                .padding(.top, 40)
            }
        }
    }

    private func saveAsPlaylist() {
        isSaving = true
        Task {
            await library.createPlaylist(named: mix.title, songIds: songs.map(\.id))
            isSaving = false
        }
    }

    // MARK: Composizione del mix

    private func load(forceRefresh: Bool = false) async {
        guard let client = session.client else { return }
        guard forceRefresh || songs.isEmpty else { return }

        isLoading = true
        defer { isLoading = false }

        switch mix.source {
        case .genre(let genre):
            songs = (try? await client.randomSongs(limit: 50, genre: genre)) ?? []

        case .discovery:
            songs = (try? await client.randomSongs(limit: 50)) ?? []

        case .similarTo(let songId):
            songs = (try? await client.similarSongs(to: songId, limit: 50)) ?? []

        case .ruscello(let id):
            if let detail = try? await session.ruscello?.mix(id) {
                songs = detail.songs
                card = detail.card
            }

        case .artist(let id, let name):
            // Si parte dai brani più noti dell'artista e si allarga ai suoi simili,
            // così il mix non è la semplice discografia.
            let top = (try? await client.topSongs(artist: name, limit: 12)) ?? []
            var collected = top

            if let info = try? await client.artistInfo(id: id) {
                for similar in info.similar.prefix(6) {
                    let theirs = (try? await client.topSongs(artist: similar.name, limit: 5)) ?? []
                    collected.append(contentsOf: theirs)
                }
            }

            // Rimuove i doppioni conservando l'ordine, poi mescola.
            var seen = Set<String>()
            songs = collected.filter { seen.insert($0.id).inserted }.shuffled()
        }
    }
}
