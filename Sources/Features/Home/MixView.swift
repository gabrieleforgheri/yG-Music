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

    private let artworkSize: CGFloat = 200
    private var tint: Color { Color(hex: mix.tintHex) }

    private var isPlayingThisMix: Bool {
        player.isPlaying && player.context.kind == .mix && player.context.id == mix.id
    }

    var body: some View {
        ZStack(alignment: .top) {
            DetailBackground(tint: tint, scrollOffset: scrollOffset)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    titleBlock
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
        let shrink = min(1, max(0, scrollOffset / (artworkSize * 1.2)))
        let size = artworkSize * (1 - shrink * 0.35)

        return ZStack(alignment: .bottom) {
            Artwork(coverArt: mix.coverArt, size: size)
            Text(mix.title.uppercased())
                .font(Typography.system(17, .heavy))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: size * 0.22)
                .background(tint)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.artworkRadius, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
        .opacity(1 - shrink)
        .frame(maxWidth: .infinity)
        .frame(height: artworkSize)
        .padding(.top, 96)
        .padding(.bottom, 18)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(mix.title)
                .font(Typography.display)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Text(t(mix.subtitle))
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(2)

            if !songs.isEmpty {
                Text("\(songs.count) brani")
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 14)
    }

    private var actionRow: some View {
        HStack(spacing: 20) {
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
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                SongRow(
                    song: song,
                    isCurrent: player.currentSong?.id == song.id,
                    onTap: { player.play(songs: songs, startAt: index, context: context) },
                    onMenu: { songMenuTarget = song }
                )
                .padding(.horizontal, Theme.Metric.screenPadding)
                .swipeToQueue(song)
            }

            if isLoading {
                ProgressView()
                    .tint(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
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
            songs = (try? await session.ruscello?.mix(id).songs) ?? []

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
