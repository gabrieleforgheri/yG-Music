import SwiftUI

/// La Home di yG Music, quando il server è Ruscello: recenti, consigli,
/// mix e classifiche composti dal server (`/app/api/home`, `/app/api/mix`),
/// come la Home della webapp (`pages/Home.svelte`).
@MainActor
final class YGHomeModel: ObservableObject {

    struct GenreShelf: Codable, Equatable {
        let genre: String
        let albums: [Album]
    }

    /// Tutto quello che la Home mostra, salvato su disco: l'ultima Home buona
    /// compare subito e un singhiozzo del server non la svuota.
    struct Data: Codable, Equatable {
        var home = RuscelloHome()
        var mixes = Mixes()
        var genres: [GenreShelf] = []
    }

    @Published private(set) var data = Data()
    @Published private(set) var hasLoaded = false
    private var restored = false

    func load(session: AppSession, seeds: [String]) async {
        if !restored {
            restored = true
            if let saved = await LibraryCache.shared.load(Data.self, from: .ygHome) { data = saved }
        }
        guard let ruscello = session.ruscello, let client = session.client else { return }

        async let home = try? ruscello.home(seeds: seeds)
        async let mixes = try? ruscello.mixes()
        async let genreList = try? client.genres()

        // una risposta mancata non cancella quello che si sta guardando
        if var fresh = await home {
            if fresh.charts.isEmpty { fresh.charts = data.home.charts }
            data.home = fresh
        }
        if let fresh = await mixes { data.mixes = fresh }

        let top = (await genreList ?? [])
            .filter { ($0.songCount ?? 0) > 0 }
            .sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
            .prefix(4)
        let shelves = await withTaskGroup(of: (Int, GenreShelf).self) { group in
            for (index, genre) in top.enumerated() {
                group.addTask {
                    let albums = (try? await client.albumList(type: "byGenre", size: 12, genre: genre.value)) ?? []
                    return (index, GenreShelf(genre: genre.value, albums: albums))
                }
            }
            var result: [(Int, GenreShelf)] = []
            for await item in group { result.append(item) }
            return result.sorted { $0.0 < $1.0 }.map(\.1).filter { !$0.albums.isEmpty }
        }
        if !shelves.isEmpty { data.genres = shelves }

        hasLoaded = true
        await LibraryCache.shared.save(data, in: .ygHome)
    }
}

/// Le pillole in cima, come Spotify: filtrano riquadri e file per tipo; i mix contano come playlist.
enum YGHomeFilter: String, CaseIterable, Identifiable {
    case all = "Tutti"
    case playlist = "Playlist"
    case album = "Album"
    case artist = "Artisti"

    var id: String { rawValue }

    func shows(_ kind: YGHomeFilter) -> Bool { self == .all || self == kind }
}

struct YGHomeContent: View {

    let filter: YGHomeFilter

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var navigator: Navigator
    @ObservedObject private var recents = RecentsStore.shared
    @StateObject private var model = YGHomeModel()
    @Environment(\.desktopMainWidth) private var mainWidth

    private var isGrid: Bool { Theme.layout.home == .grid }
    private var data: YGHomeModel.Data { model.data }

    var body: some View {
        Group {
            if isEmpty {
                VStack(spacing: 8) {
                    Text("Ancora niente qui")
                        .font(Typography.system(16, .bold))
                        .foregroundStyle(Theme.Color.textSecondary)
                    Text("Ascolta qualcosa e lo ritroverai qui.")
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            }

            if !shownTiles.isEmpty { tilesGrid }

            // L'ordine della Home di Spotify (owner, 12/10/2026): fatti per te, torna ad ascoltare,
            // ascoltati di recente, i mix, simili a un artista, consigli, artisti preferiti, e solo
            // dopo classifiche e tendenze.
            mixShelf(t("Fatti per te"), data.mixes.forYou + data.mixes.repeat + data.mixes.daily)

            if !data.home.frequent.isEmpty {
                albumShelf(
                    t("Torna ad ascoltare"),
                    albums: data.home.frequent,
                    showAll: .albumCollection(title: "Torna ad ascoltare", type: "frequent", genre: nil)
                )
            }

            if !shownRecent.isEmpty {
                section(t("Ascoltati di recente"), showAll: .recentlyPlayed) {
                    Shelf(items: shownRecent, asGrid: isGrid) { item in
                        NavigationLink(value: item.route) {
                            ShelfCard(
                                coverArt: item.cover,
                                title: item.title,
                                subtitle: item.subtitle,
                                isCircular: item.kind == .artist,
                                placeholderSymbol: item.kind == .artist ? "person.fill" : "music.note"
                            )
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.97))
                    }
                }
            }

            mixShelf(t("Mix dei tuoi artisti"), data.mixes.artist)
            mixShelf(t("Mix per genere"), data.mixes.genre)

            if filter.shows(.artist) {
                ForEach(data.home.because) { because in
                    section(t("Se ti piace %@", because.artist.name)) {
                        artistShelf(because.artists)
                    }
                }
            }

            if filter.shows(.album), !data.home.forYou.isEmpty {
                section(t("Consigliati per te")) {
                    Shelf(items: data.home.forYou, asGrid: isGrid) { pick in
                        NavigationLink(value: Route.album(id: pick.id, title: pick.name)) {
                            ShelfCard(coverArt: pick.coverArt, title: pick.name, subtitle: pick.artist, playAlbumId: pick.id)
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.97))
                    }
                }
            }

            if filter.shows(.artist), !library.followedArtists.isEmpty {
                section(t("I tuoi artisti preferiti")) { artistShelf(library.followedArtists) }
            }

            mixShelf(t("Classifiche"), data.mixes.charts.filter { $0.featured == true }, showAll: .charts(data.mixes.charts))

            if !data.home.charts.isEmpty {
                albumShelf(t("Di tendenza"), albums: data.home.charts, showAll: nil)
            }

            ForEach(filter.shows(.album) ? data.genres : [], id: \.genre) { shelf in
                albumShelf(t("Il meglio di %@", shelf.genre), albums: shelf.albums, showAll: .genre(name: shelf.genre))
            }
        }
        // Si ricarica tornando sulla Home, dopo un brano nuovo o un "mi piace",
        // con un attimo di calma: recenti e consigli seguono i gusti.
        .task(id: reloadKey) {
            if model.hasLoaded { try? await Task.sleep(for: .seconds(1.5)) }
            guard !Task.isCancelled else { return }
            await model.load(session: session, seeds: recents.artists)
        }
    }

    private var reloadKey: String {
        "\(recents.artists.first ?? "")|\(library.likedSongs.count)"
    }

    // MARK: Riquadri in cima

    struct Tile: Identifiable {
        let key: String
        let title: String
        var cover: String?
        var isRound = false
        var isLiked = false
        let route: Route
        var album: Album?
        var id: String { key }

        var kind: YGHomeFilter {
            switch route {
            case .likedSongs, .playlist, .mix: return .playlist
            case .artist: return .artist
            default: return .album
            }
        }
    }

    private var likedTile: Tile {
        Tile(key: "liked", title: t("Brani che ti piacciono"), isLiked: true, route: .likedSongs)
    }

    private func albumTile(_ album: Album) -> Tile {
        Tile(key: "album" + album.id, title: album.name, cover: album.coverArt, route: .album(id: album.id, title: album.name), album: album)
    }

    private func playlistTile(_ id: String) -> Tile? {
        if id == "liked" { return likedTile }
        guard let playlist = library.playlists.first(where: { $0.id == id }) else { return nil }
        return Tile(key: "playlist" + playlist.id, title: playlist.name, cover: playlist.coverArt, route: .playlist(id: playlist.id, name: playlist.name))
    }

    private func recentTile(_ item: RecentsStore.Item) -> Tile {
        if item.kind == .liked { return likedTile }
        return Tile(key: item.key, title: item.title, cover: item.cover, isRound: item.kind == .artist, route: route(for: item))
    }

    /// Prima le playlist più ascoltate in questi giorni (al massimo 4), poi gli
    /// album più ascoltati (2), poi quello suonato di recente; per riempire i
    /// preferiti, le altre playlist e, per chi è appena arrivato, le classifiche.
    /// Sempre in numero pari: la griglia è a due colonne.
    private var tiles: [Tile] {
        let lists = data.home.lately.playlists.compactMap(playlistTile)
        let albums = data.home.lately.albums.map(albumTile)
        let recent = recents.items.map(recentTile) + data.home.recent.map(albumTile)
        var all = Array(lists.prefix(4)) + Array(albums.prefix(2)) + recent + lists + albums
        if !library.likedSongs.isEmpty { all.append(likedTile) }
        all += library.playlists.compactMap { playlistTile($0.id) }
        var seen = Set<String>()
        let mine = all.filter { seen.insert($0.key).inserted }
        let fill = data.home.charts.map(albumTile).filter { !seen.contains($0.key) }
        var out = mine.count >= 4 ? Array(mine.prefix(8)) : Array((mine + fill).prefix(8))
        if out.count % 2 == 1, let extra = fill.first(where: { f in !out.contains { $0.key == f.key } }) {
            out.append(extra)
        }
        return out
    }

    private var shownTiles: [Tile] { tiles.filter { filter.shows($0.kind) } }

    private var tilesGrid: some View {
        LazyVGrid(
            columns: quickPickColumns(mainWidth),
            spacing: 8
        ) {
            ForEach(shownTiles) { tile in
                NavigationLink(value: tile.route) {
                    HStack(spacing: 8) {
                        if tile.isLiked {
                            LikedSongsTile(size: Theme.Metric.quickPickArtwork)
                        } else {
                            Artwork(
                                coverArt: tile.cover,
                                size: Theme.Metric.quickPickArtwork,
                                cornerRadius: 4,
                                isCircular: tile.isRound,
                                placeholderSymbol: tile.isRound ? "person.fill" : "music.note"
                            )
                        }
                        Text(tile.title)
                            .font(Typography.system(13, .bold))
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.trailing, 8)
                    .frame(height: Theme.Metric.quickPickArtwork)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Theme.Color.textPrimary.opacity(0.1))
                    )
                }
                .buttonStyle(PressableButtonStyle(scale: 0.97))
                .collectionContextMenu(tile.album.map { CollectionTarget.album($0) }, in: navigator)
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
    }

    // MARK: Ascoltati di recente

    struct RecentCard: Identifiable {
        let key: String
        let kind: RecentsStore.Item.Kind
        let title: String
        let subtitle: String
        let cover: String?
        let route: Route
        var id: String { key }
    }

    /// Prima quello suonato qui, poi gli ascolti del server, al massimo 12.
    private var recentCards: [RecentCard] {
        let local = recents.items.filter { $0.kind != .liked }.map { item in
            RecentCard(
                key: item.key,
                kind: item.kind,
                title: item.title,
                subtitle: item.kind == .artist ? t("Artista") : item.kind == .playlist ? t("Playlist") : (item.subtitle ?? ""),
                cover: item.cover,
                route: route(for: item)
            )
        }
        let server = data.home.recent.map { album in
            RecentCard(
                key: "album" + album.id, kind: .album, title: album.name, subtitle: album.artist ?? "",
                cover: album.coverArt, route: .album(id: album.id, title: album.name)
            )
        }
        var seen = Set<String>()
        return Array((local + server).filter { seen.insert($0.key).inserted }.prefix(12))
    }

    private var shownRecent: [RecentCard] {
        recentCards.filter { card in
            switch card.kind {
            case .artist: return filter.shows(.artist)
            case .playlist, .liked: return filter.shows(.playlist)
            case .album: return filter.shows(.album)
            }
        }
    }

    private func route(for item: RecentsStore.Item) -> Route {
        switch item.kind {
        case .album: return .album(id: item.id, title: item.title)
        case .playlist: return .playlist(id: item.id, name: item.title)
        case .artist: return .artist(id: item.id, name: item.title)
        case .liked: return .likedSongs
        }
    }

    // MARK: File

    /// Una pillola che lascia la pagina vuota mostra una riga invece del nulla.
    private var isEmpty: Bool {
        guard filter != .all, model.hasLoaded, shownTiles.isEmpty, shownRecent.isEmpty else { return false }
        switch filter {
        case .playlist:
            return [data.mixes.forYou, data.mixes.repeat, data.mixes.charts, data.mixes.daily, data.mixes.artist, data.mixes.genre].allSatisfy(\.isEmpty)
        case .album:
            return data.home.forYou.isEmpty && data.home.frequent.isEmpty && data.home.charts.isEmpty && data.genres.isEmpty
        case .artist:
            return data.home.because.isEmpty && library.followedArtists.isEmpty
        case .all:
            return false
        }
    }

    @ViewBuilder
    private func mixShelf(_ title: String, _ mixes: [RuscelloMix], showAll: Route? = nil) -> some View {
        if !mixes.isEmpty, filter.shows(.playlist) {
            section(title, showAll: showAll) {
                Shelf(items: mixes, asGrid: isGrid) { card in
                    NavigationLink(value: Route.mix(card.asMix)) {
                        MixCard(mix: card.asMix)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.97))
                }
            }
        }
    }

    @ViewBuilder
    private func albumShelf(_ title: String, albums: [Album], showAll: Route?) -> some View {
        if filter.shows(.album) {
            section(title, showAll: showAll) {
                Shelf(items: albums, asGrid: isGrid) { album in
                    NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                        ShelfCard(coverArt: album.coverArt, title: album.name, subtitle: album.artist, playAlbumId: album.id)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.97))
                    .collectionContextMenu(.album(album), in: navigator)
                }
            }
        }
    }

    private func artistShelf(_ artists: [Artist]) -> some View {
        Shelf(items: artists, asGrid: isGrid) { artist in
            NavigationLink(value: Route.artist(id: artist.id, name: artist.name)) {
                ShelfCard(
                    coverArt: artist.imageURL == nil ? artist.id : nil,
                    title: artist.name,
                    subtitle: t("Artista"),
                    remoteURL: artist.imageURL,
                    isCircular: true,
                    placeholderSymbol: "person.fill"
                )
            }
            .buttonStyle(PressableButtonStyle(scale: 0.97))
            .collectionContextMenu(.artist(artist), in: navigator)
        }
    }

    private func section<Content: View>(
        _ title: String,
        showAll: Route? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title) {
                if let showAll {
                    NavigationLink(value: showAll) {
                        Text("Mostra tutto")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
            }
            content()
        }
    }
}

/// "Mostra tutto" della fila Classifiche: la Top 50 di ogni paese, a griglia
/// (nella webapp `Albums.svelte` col tipo `classifiche`).
struct ChartsView: View {

    let charts: [RuscelloMix]

    /// Sul telefono due colonne larghe mezza pagina; sul Mac quante ne stanno nella colonna.
    private var side: CGFloat {
        Platform.isDesktop ? Theme.Metric.shelfCard : (UIScreen.main.bounds.width - Theme.Metric.screenPadding * 2 - Theme.Metric.cardSpacing) / 2
    }

    private var columns: [GridItem] {
        Platform.isDesktop
            ? [GridItem(.adaptive(minimum: side), spacing: Theme.Metric.cardSpacing, alignment: .top)]
            : [GridItem(.fixed(side), spacing: Theme.Metric.cardSpacing, alignment: .top), GridItem(.fixed(side), alignment: .top)]
    }

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                    ForEach(charts) { card in
                        NavigationLink(value: Route.mix(card.asMix)) {
                            MixCard(mix: card.asMix)
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.97))
                    }
                }
                .environment(\.shelfCardSize, side)
                .padding(.horizontal, Theme.Metric.screenPadding)
                .padding(.top, 8)
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .navigationTitle(t("Classifiche"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}
