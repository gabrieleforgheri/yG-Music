import SwiftUI

/// Pagina di un genere raggiunta da "Sfoglia tutto": testata colorata,
/// griglia di album e una selezione di brani.
struct GenreView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    let genre: String

    @State private var albums: [Album] = []
    /// Ruscello, come Spotify: prima le playlist editoriali di Deezer del genere.
    @State private var playlists: [Album] = []
    @State private var songs: [Song] = []
    @State private var isLoading = true
    @State private var scrollOffset: CGFloat = 0
    @State private var songMenuTarget: Song?

    private var tint: Color {
        let hash = genre.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        let palette: [UInt32] = [
            0xE8115B, 0x1E3264, 0x148A08, 0x8D67AB, 0xE13300, 0x0D73EC, 0xBA5D07, 0x503750,
            0x477D95, 0x777777, 0xD84000, 0x27856A, 0xAF2896, 0x8C1932, 0xDC148C, 0x006450
        ]
        return Color(hex: palette[Int(hash % UInt32(palette.count))])
    }

    var body: some View {
        ZStack(alignment: .top) {
            DetailBackground(tint: tint, scrollOffset: scrollOffset)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(genre)
                        .font(Typography.system(36, .black))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(2)
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.top, 100)
                        .padding(.bottom, 20)

                    if !songs.isEmpty {
                        HStack(spacing: 20) {
                            Spacer()
                            PrimaryPlayButton(isPlaying: isPlayingThisGenre) {
                                if isPlayingThisGenre {
                                    player.pause()
                                } else if player.shuffleEnabled {
                                    player.playShuffled(songs: songs, context: context)
                                } else {
                                    player.play(songs: songs, startAt: 0, context: context)
                                }
                            }
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.bottom, 20)
                    }

                    if !playlists.isEmpty {
                        Text("Playlist")
                            .font(Typography.sectionHeader)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.bottom, 12)

                        LazyVGrid(
                            columns: gridColumns,
                            spacing: 20
                        ) {
                            ForEach(playlists) { playlist in
                                NavigationLink(value: Route.playlist(id: playlist.id, name: playlist.name)) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Artwork(coverArt: playlist.coverArt, size: gridItemSize)
                                        Text(playlist.name)
                                            .font(Typography.cardTitle)
                                            .foregroundStyle(Theme.Color.textPrimary)
                                            .lineLimit(2)
                                        Text(playlist.artist ?? "")
                                            .font(Typography.subtitle)
                                            .foregroundStyle(Theme.Color.textSecondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(PressableButtonStyle(scale: 0.97))
                            }
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.bottom, Theme.Metric.sectionSpacing)
                    }

                    if !albums.isEmpty {
                        Text("Album")
                            .font(Typography.sectionHeader)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.bottom, 12)

                        LazyVGrid(
                            columns: gridColumns,
                            spacing: 20
                        ) {
                            ForEach(albums) { album in
                                NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Artwork(coverArt: album.coverArt, size: gridItemSize)
                                        Text(album.name)
                                            .font(Typography.cardTitle)
                                            .foregroundStyle(Theme.Color.textPrimary)
                                            .lineLimit(2)
                                        Text(album.artist ?? "")
                                            .font(Typography.subtitle)
                                            .foregroundStyle(Theme.Color.textSecondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(PressableButtonStyle(scale: 0.97))
                            }
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.bottom, Theme.Metric.sectionSpacing)
                    }

                    if !songs.isEmpty {
                        Text(t(session.isRuscello ? "Brani popolari" : "Brani del genere"))
                            .font(Typography.sectionHeader)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.bottom, 8)

                        ForEach(Array(songs.prefix(session.isRuscello ? 10 : 30).enumerated()), id: \.element.id) { index, song in
                            SongRow(
                                song: song,
                                style: session.isRuscello ? .ranked(index + 1) : .artwork,
                                isCurrent: player.currentSong?.id == song.id,
                                onTap: { player.play(songs: songs, startAt: index, context: context) },
                                onMenu: { songMenuTarget = song },
                                index: index,
                                select: SongSelect(list: "genre:" + genre, row: index, songs: { songs })
                            )
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .swipeToQueue(song)
                        }
                    }

                    if isLoading {
                        ProgressView()
                            .tint(Theme.Color.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                    }
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)

            CollapsingNavBar(
                title: genre,
                progress: min(1, max(0, (scrollOffset - 90) / 60)),
                tint: tint,
                onBack: { dismiss() },
                trailing: { EmptyView() }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .slideUpSheet(item: $songMenuTarget, heightRatio: 0.62) { SongActionSheet(song: $0) }
    }

    /// Sul telefono due colonne larghe mezza pagina; sul Mac quante ne stanno nella colonna.
    private var gridItemSize: CGFloat {
        Platform.isDesktop ? 160 : (UIScreen.main.bounds.width - Theme.Metric.screenPadding * 2 - 16) / 2
    }

    private var gridColumns: [GridItem] {
        Platform.isDesktop
            ? [GridItem(.adaptive(minimum: 160), spacing: 16, alignment: .topLeading)]
            : [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]
    }

    private var isPlayingThisGenre: Bool {
        player.isPlaying && player.context.kind == .mix && player.context.id == genre
    }

    private var context: PlaybackContext {
        PlaybackContext(kind: .mix, title: genre, id: genre)
    }

    private func load() async {
        guard let client = session.client else { return }
        isLoading = true
        defer { isLoading = false }

        if let ruscello = session.ruscello {
            // non la classifica degli album del genere: Deezer ne dà da 2 a 8.
            // ponytail: un genere con "/" nel nome spezza il percorso; codificarlo se capita
            async let playlistTask = try? ruscello.get("genere/\(genre)/playlist", as: [Album].self)
            async let songTask = try? client.songsByGenre(genre, count: 30)
            playlists = await playlistTask ?? []
            songs = await songTask ?? []
            return
        }

        async let albumTask = try? client.albumList(type: "byGenre", size: 30, genre: genre)
        async let songTask = try? client.randomSongs(limit: 50, genre: genre)

        albums = await albumTask ?? []
        songs = await songTask ?? []
    }
}
