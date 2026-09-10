import SwiftUI

/// Brani che ti piacciono: intestazione viola sfumata e lista dei preferiti.
struct LikedSongsView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.dismiss) private var dismiss

    @State private var scrollOffset: CGFloat = 0
    @State private var songMenuTarget: Song?
    @State private var searchText = ""
    @State private var isSearchVisible = false

    /// Identificativo con cui i preferiti compaiono fra le raccolte scaricate.
    static let collectionId = "liked"

    private let artworkSize: CGFloat = 200
    private let tint = Color(hex: 0x4300B0)

    /// Senza server si usano i preferiti salvati insieme ai file scaricati.
    private var source: [Song] {
        if connectivity.isOffline || library.likedSongs.isEmpty {
            let local = downloads.songs(inCollection: Self.collectionId)
            if !local.isEmpty { return local }
        }
        return library.likedSongs
    }

    private var songs: [Song] {
        guard !searchText.isEmpty else { return source }
        return source.filter {
            $0.title.localizedCaseInsensitiveContains(searchText)
                || ($0.artist ?? "").localizedCaseInsensitiveContains(searchText)
        }
    }

    private var isPlayingLiked: Bool {
        player.isPlaying && player.context.kind == .liked
    }

    var body: some View {
        ZStack(alignment: .top) {
            DetailBackground(tint: tint, scrollOffset: scrollOffset)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    titleBlock
                    actionRow

                    if isSearchVisible {
                        searchField
                    }

                    trackList
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)
            .refreshable { await library.refresh() }

            CollapsingNavBar(
                title: "Brani che ti piacciono",
                progress: min(1, max(0, (scrollOffset - artworkSize * 0.55) / 60)),
                tint: tint,
                onBack: { dismiss() },
                trailing: { EmptyView() }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await library.refresh()
            downloads.restoreState(forCollection: Self.collectionId, songs: library.likedSongs)
        }
        .sheet(item: $songMenuTarget) { SongActionSheet(song: $0) }
    }

    private var header: some View {
        let shrink = min(1, max(0, scrollOffset / (artworkSize * 1.2)))
        let size = artworkSize * (1 - shrink * 0.35)

        return LikedSongsTile(size: size)
            .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
            .opacity(1 - shrink)
            .frame(maxWidth: .infinity)
            .frame(height: artworkSize)
            .padding(.top, 96)
            .padding(.bottom, 18)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Brani che ti piacciono")
                .font(Typography.display)
                .foregroundStyle(Theme.Color.textPrimary)

            HStack(spacing: 8) {
                ProfileAvatar(name: session.username, size: 22)
                Text(session.username)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
            }

            Text(source.count == 1 ? "1 brano" : "\(source.count) brani")
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 14)
    }

    private var actionRow: some View {
        HStack(spacing: 20) {
            Button {
                withAnimation(Theme.Motion.control) { isSearchVisible.toggle() }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Cerca fra i preferiti")

            DownloadButton(state: downloads.state(forCollection: LikedSongsView.collectionId)) {
                downloads.toggle(
                    DownloadedCollection(
                        id: LikedSongsView.collectionId,
                        kind: .liked,
                        title: "Brani che ti piacciono",
                        subtitle: "\(source.count) brani",
                        coverArt: nil,
                        songIds: source.map(\.id)
                    ),
                    songs: source
                )
            }

            Spacer()

            Button {
                player.shuffleEnabled.toggle()
                if player.shuffleEnabled, !songs.isEmpty {
                    player.playShuffled(
                        songs: songs,
                        context: PlaybackContext(kind: .liked, title: "Brani che ti piacciono", id: nil)
                    )
                }
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 22))
                    .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            PrimaryPlayButton(isPlaying: isPlayingLiked) {
                if isPlayingLiked {
                    player.pause()
                } else {
                    player.play(
                        songs: songs,
                        startAt: 0,
                        context: PlaybackContext(kind: .liked, title: "Brani che ti piacciono", id: nil)
                    )
                }
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 16)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundStyle(Theme.Color.textSecondary)
            TextField(
                "",
                text: $searchText,
                prompt: Text("Cerca fra i preferiti").foregroundStyle(Theme.Color.textSecondary)
            )
            .font(Typography.subtitle)
            .foregroundStyle(Theme.Color.textPrimary)
            .autocorrectionDisabled()
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.Color.field))
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 12)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var trackList: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                SongRow(
                    song: song,
                    isCurrent: player.currentSong?.id == song.id,
                    onTap: {
                        player.play(
                            songs: songs,
                            startAt: index,
                            context: PlaybackContext(kind: .liked, title: "Brani che ti piacciono", id: nil)
                        )
                    },
                    onMenu: { songMenuTarget = song }
                )
                .padding(.horizontal, Theme.Metric.screenPadding)
            }

            if songs.isEmpty {
                EmptyStateView(
                    symbol: "heart",
                    title: searchText.isEmpty ? "Nessun brano preferito" : "Nessun risultato",
                    message: searchText.isEmpty
                        ? "Tocca il cuore su un brano per ritrovarlo qui."
                        : nil
                )
                .padding(.top, 50)
            }
        }
    }
}
