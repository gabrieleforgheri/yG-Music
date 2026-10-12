import SwiftUI

/// Brani che ti piacciono.
///
/// Ha un impianto tutto suo, diverso da album e playlist: in cima la barra di
/// ricerca affiancata da Ordina, poi il titolo con il conteggio, e la riga di
/// comandi con scarica, casuale e riproduci.
struct LikedSongsView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.dismiss) private var dismiss

    @State private var scrollOffset: CGFloat = 0
    @State private var songMenuTarget: Song?
    @State private var savedInTarget: Song?
    @State private var findText = ""
    @State private var isFinding = false
    @AppStorage("likedSort") private var storedSort: String = LikedSort.recent.rawValue
    @AppStorage("likedSortDescending") private var isDescending = true

    private var sort: LikedSort {
        get { LikedSort(rawValue: storedSort) ?? .recent }
        nonmutating set { storedSort = newValue.rawValue }
    }
    @State private var isSortPresented = false
    /// Chip dei generi, come Spotify: il genere scelto è quello che suona.
    @State private var genre: String?
    /// I consigli dello Smart Shuffle in mezzo alle righe.
    @State private var picks: [Song] = []

    private var genres: [String] {
        guard session.isRuscello else { return [] }
        return PickRow.topGenres(source, min: session.me?.likedGenresMin ?? 30, max: session.me?.likedGenresMax ?? 8)
    }
    private var smartOk: Bool { session.isRuscello && source.count >= 15 }
    private var isSmartOn: Bool { smartOk && player.q.shuffle && player.q.smart == true }
    private var rows: [PickRow] {
        PickRow.interleave(songs, findText.isEmpty && genre == nil ? picks : [])
    }

    /// Identificativo con cui i preferiti compaiono fra le raccolte scaricate.
    static let collectionId = "liked"

    @Environment(\.desktopMainWidth) private var mainWidth
    private var tint: Color { Theme.Color.likedTint }
    private var artworkSize: CGFloat { Hero.artSize(230, 0.56, mainWidth) }

    enum LikedSort: String, CaseIterable, Identifiable {
        case recent = "Aggiunti di recente"
        case title = "Titolo"
        case artist = "Artista"
        case album = "Album"

        var id: String { rawValue }
    }

    /// Senza server si usano i preferiti salvati insieme ai file scaricati.
    private var source: [Song] {
        if connectivity.isOffline || library.likedSongs.isEmpty {
            let local = downloads.songs(inCollection: Self.collectionId)
            if !local.isEmpty { return local }
        }
        return library.likedSongs
    }

    private var songs: [Song] {
        var result = source
        switch sort {
        case .recent: break
        case .title: result.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist: result.sort { ($0.artist ?? "").localizedCaseInsensitiveCompare($1.artist ?? "") == .orderedAscending }
        case .album: result.sort { ($0.album ?? "").localizedCaseInsensitiveCompare($1.album ?? "") == .orderedAscending }
        }
        if sort == .recent ? !isDescending : isDescending { result.reverse() }
        if let genre, genres.contains(genre) { result = result.filter { $0.genre == genre } }
        guard !findText.isEmpty else { return result }
        return result.filter {
            $0.title.localizedCaseInsensitiveContains(findText)
                || ($0.artist ?? "").localizedCaseInsensitiveContains(findText)
        }
    }

    private var isPlayingLiked: Bool {
        player.isPlaying && player.context.kind == .liked
    }

    private var context: PlaybackContext {
        PlaybackContext(kind: .liked, title: t("Brani che ti piacciono"), id: "liked")
    }

    var body: some View {
        ZStack(alignment: .top) {
            DetailBackground(tint: tint, scrollOffset: scrollOffset)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 52)
                    searchRow
                    HeroStack(top: 0) { artworkHeader } info: { titleBlock }
                    actionRow
                    genreChips
                    trackList
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)
            .refreshable {
                guard !connectivity.isOffline else { return }
                await library.refresh()
            }

            CollapsingNavBar(
                title: "Brani che ti piacciono",
                progress: min(1, max(0, (scrollOffset - artworkSize * 0.5) / 60)),
                tint: tint,
                onBack: { dismiss() },
                trailing: { EmptyView() }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await library.refresh()
            // solo con l'elenco del server: quello del telefono può essere a metà
            if !connectivity.isOffline, !library.likedSongs.isEmpty {
                downloads.resync(collectionId: Self.collectionId, songs: library.likedSongs)
            }
        }
        .slideUpSheet(item: $songMenuTarget, heightRatio: 0.62) { SongActionSheet(song: $0) }
        .task(id: isSmartOn) { picks = isSmartOn ? await player.smartPicks(for: Self.collectionId) : [] }
        .slideUpSheet(item: $savedInTarget, heightRatio: 0.62) { SavedInSheet(song: $0) }
        #if DEBUG
        .onAppear { if DebugAutoLogin.opensFind { isFinding = true } }
        #endif
        .slideUpSheet(isPresented: $isSortPresented, heightRatio: 0.42) {
            SortSheet(
                options: LikedSort.allCases,
                label: { $0.rawValue },
                selection: Binding(get: { sort }, set: { sort = $0 }),
                isDescending: $isDescending
            )
        }
        .onReceive(DesktopLayout.shared.$findInPage.dropFirst()) { _ in
            if DesktopLayout.shared.path.last == .likedSongs { isFinding = true }
        }
        .appCover(isPresented: $isFinding) {
            FindInListView(
                title: "Cerca nei brani che ti piacciono",
                songs: source,
                context: context
            )
        }
    }

    /// Campo di ricerca e pulsante Ordina, affiancati sopra la copertina.
    private var searchRow: some View {
        HStack(spacing: 10) {
            Button {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { isFinding = true }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(Typography.system(15, .semibold))
                    Text("Cerca nei brani che ti piacciono")
                        .font(Typography.system(14, .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.Color.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.Color.textPrimary.opacity(0.14)))
            }
            .buttonStyle(.hand)

            Button {
                isSortPresented = true
            } label: {
                Text("Ordina")
                    .font(Typography.system(14, .semibold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Theme.Color.textPrimary.opacity(0.14)))
            }
            .buttonStyle(.hand)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 22)
    }

    private var artworkHeader: some View {
        let shrink = Platform.isDesktop ? 0 : min(1, max(0, scrollOffset / (artworkSize * 1.2)))
        let size = artworkSize * (1 - shrink * 0.35)

        return LikedSongsTile(size: size)
            .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
            .opacity(1 - shrink)
            .heroArtFrame(artworkSize, bottom: 18)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Brani che ti piacciono")
                .font(Hero.titleFont(t("Brani che ti piacciono"), mainWidth))
                .foregroundStyle(Theme.Color.textPrimary)

            Text(tCount(source.count, one: "1 brano", many: "%lld brani"))
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .heroInfoPadding(bottom: 14)
    }

    private var actionRow: some View {
        HStack(spacing: 20) {
            DownloadButton(state: downloads.state(forCollection: Self.collectionId)) {
                downloads.toggle(
                    DownloadedCollection(
                        id: Self.collectionId,
                        kind: .liked,
                        title: t("Brani che ti piacciono"),
                        subtitle: tCount(source.count, one: "1 brano", many: "%lld brani"),
                        coverArt: nil,
                        songIds: source.map(\.id)
                    ),
                    songs: source
                )
            }

            Spacer()

            Button {
                player.toggleShuffle(smartOk: smartOk)
            } label: {
                Image(systemName: "shuffle")
                    .font(Typography.system(22))
                    .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
                    .overlay(alignment: .topTrailing) {
                        if isSmartOn {
                            Image(systemName: "sparkle")
                                .font(Typography.system(9, .bold))
                                .foregroundStyle(Theme.Color.accent)
                                .offset(x: 7, y: -5)
                        }
                    }
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            PrimaryPlayButton(isPlaying: isPlayingLiked) {
                if isPlayingLiked {
                    player.pause()
                } else if player.shuffleEnabled {
                    player.playShuffled(songs: songs, context: context)
                } else {
                    player.play(songs: songs, startAt: 0, context: context)
                }
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var genreChips: some View {
        if !genres.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(genres, id: \.self) { name in
                        FilterChip(title: name, isSelected: genre == name) {
                            genre = genre == name ? nil : name
                        }
                    }
                }
                .padding(.horizontal, Theme.Metric.screenPadding)
            }
            .padding(.bottom, 12)
        }
    }

    private var trackList: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                switch row {
                case .track(let index, let song):
                    SongRow(
                        song: song,
                        isCurrent: player.currentSong?.id == song.id,
                        showsSaveButton: true,
                        onTap: { player.play(songs: songs, startAt: index, context: context) },
                        onMenu: { songMenuTarget = song },
                        onSavedTapped: { savedInTarget = $0 },
                        index: index,
                        select: SongSelect(list: "liked", row: index, songs: { songs })
                    )
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .swipeToQueue(song)
                case .pick(let song):
                    SongRow(
                        song: song,
                        onTap: { player.playSuggestion(song, songs: songs, context: context) },
                        onSuggestAdd: {
                            Task {
                                guard let more = await player.addSuggestion(song, in: context),
                                      let at = picks.firstIndex(where: { $0.id == song.id })
                                else { return }
                                picks.replaceSubrange(at...at, with: more)
                            }
                        },
                        onSuggestRemove: {
                            picks.removeAll { $0.id == song.id }
                            player.hideSuggestion(song, in: context)
                        }
                    )
                    .padding(.horizontal, Theme.Metric.screenPadding)
                }
            }

            if songs.isEmpty {
                EmptyStateView(
                    symbol: "heart",
                    title: "Nessun brano preferito",
                    message: "Tocca il cuore su un brano per ritrovarlo qui."
                )
                .padding(.top, 50)
            }
        }
    }
}
