import SwiftUI

/// Pagina di un artista: foto a tutta larghezza in testa con il nome sovrapposto,
/// brani più ascoltati, discografia e artisti simili.
struct ArtistView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var navigator: Navigator
    @Environment(\.dismiss) private var dismiss

    let artistId: String
    let placeholderName: String

    @State private var artist: Artist?
    @State private var info: ArtistInfo?
    @State private var topSongs: [Song] = []
    @State private var tint: Color = Theme.Color.artworkPlaceholder
    @State private var scrollOffset: CGFloat = 0
    @State private var isShowingAllTopSongs = false
    @State private var songMenuTarget: Song?
    @State private var isBiographyExpanded = false
    /// Da Spotify, tramite Ruscello: ascoltatori, foto, galleria, biografia, ascolti dei brani.
    @State private var stats = ArtistStats()
    /// I 50 brani più noti: i primi 10 sono i Popolari, gli altri danno "Appare in".
    @State private var featured: [Song] = []
    /// Con Ruscello il corpo aspetta popolari e ascolti (questi al massimo 1,5 s),
    /// così la pagina non cambia forma un attimo dopo.
    @State private var isReady = false
    @State private var isAboutOpen = false
    @Environment(\.desktopMainWidth) private var mainWidth

    /// Altezza dell'immagine di testa a riposo.
    private let headerHeight: CGFloat = 340

    private var name: String { artist?.name ?? placeholderName }
    private var albums: [Album] {
        (artist?.albums ?? []).sorted { ($0.year ?? 0) > ($1.year ?? 0) }
    }
    private var singles: [Album] { albums.filter { $0.releaseGroup == .single } }
    private var fullAlbums: [Album] { albums.filter { $0.releaseGroup == .album } }
    private var compilations: [Album] { albums.filter { $0.releaseGroup == .compilation } }

    /// "Appare in", come Spotify: album di altri dove l'artista è su un brano noto.
    private var appearsOn: [Album] {
        let own = Set(albums.map(\.id))
        var seen = Set<String>()
        return featured.compactMap { song in
            guard let albumId = song.albumId, song.artistId != artistId, !own.contains(albumId),
                  seen.insert(albumId).inserted else { return nil }
            return Album(id: albumId, name: song.album ?? "", artist: song.artist, artistId: song.artistId,
                         coverArt: song.coverArt, songCount: nil, duration: nil, year: nil, genre: nil,
                         created: nil, starred: nil, playCount: nil, song: nil)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    photoHeader
                    actionRow
                    if isReady || !session.isRuscello {
                        popularSongs
                        discography
                        similarArtists
                        about
                    }
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)
            .ignoresSafeArea(edges: .top)
            // Lo scorrimento verticale non deve contendere i movimenti
            // orizzontali al ritorno dal bordo.
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)

            CollapsingNavBar(
                title: name,
                progress: min(1, max(0, (scrollOffset - headerHeight * 0.62) / 60)),
                tint: tint,
                showsBackdropCircle: true,
                onBack: { dismiss() },
                trailing: { EmptyView() }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .slideUpSheet(item: $songMenuTarget, heightRatio: 0.62) { SongActionSheet(song: $0) }
        .slideUpSheet(isPresented: $isAboutOpen, heightRatio: 0.85) {
            ArtistAboutSheet(name: name, stats: stats)
        }
    }

    // MARK: Testata

    /// L'immagine si allarga tirando verso il basso e resta ancorata in alto scorrendo.
    private var photoHeader: some View {
        GeometryReader { proxy in
            let minY = proxy.frame(in: .named(ScrollOffsetReader.space)).minY
            let stretch = max(0, minY)

            ZStack(alignment: .bottomLeading) {
                ArtistPhoto(url: photoURL, tint: tint)
                    .frame(width: proxy.size.width, height: headerHeight + stretch)
                    .clipped()

                LinearGradient(
                    colors: [.clear, Theme.Color.base.opacity(0.4), Theme.Color.base],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .frame(height: headerHeight + stretch)

                VStack(alignment: .leading, spacing: 6) {
                    Text(name)
                        // sul Mac il titolo grande di Spotify: `clamp(48px, 6vw, 96px)`
                        .font(Typography.system(Platform.isDesktop ? min(96, max(48, mainWidth * 0.09)) : 42, .black))
                        .accessibilityIdentifier("artist.title")
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    if let listeners = stats.listeners {
                        Text(t("%@ ascoltatori mensili", listeners.formatted(.number.notation(.compactName))))
                            .font(Typography.system(14, .medium))
                            .foregroundStyle(Theme.Color.textPrimary)
                    }
                }
                .shadow(color: .black.opacity(0.5), radius: 8, y: 2)
                .padding(.horizontal, Platform.isDesktop ? 24 : Theme.Metric.screenPadding)
                .padding(.bottom, Platform.isDesktop ? 24 : 14)
            }
            .frame(width: proxy.size.width, height: headerHeight + stretch)
            .offset(y: -stretch)
        }
        .frame(height: headerHeight)
        .onRightClick { if let artist { navigator.contextTarget = .artist(artist) } }
    }

    /// Solo l'immagine grande di `getArtistInfo2` è affidabile su Navidrome:
    /// `artistImageUrl` e le varianti ridotte possono rispondere con un errore.
    /// Con Ruscello la testata larga di Spotify, poi la sua foto, poi quella di Deezer;
    /// dopo la risposta di Spotify, perché la foto di Deezer non lampeggi prima.
    private var photoURL: URL? {
        if session.isRuscello {
            guard isReady else { return nil }
            let raw = stats.header ?? stats.avatar ?? info?.largeImageUrl ?? artist?.artistImageUrl
            return raw.flatMap(URL.init(string:))
        }
        guard let raw = info?.largeImageUrl ?? info?.mediumImageUrl else { return nil }
        return URL(string: raw)
    }

    // MARK: Azioni

    private var actionRow: some View {
        HStack(spacing: 18) {
            if let artist {
                PillButton(title: library.isFollowed(artist) ? "Segui già" : "Segui") {
                    if !library.isFollowed(artist) { Haptics.check() }
                    library.toggleFollow(artist: artist)
                }
            }

            Button {
                guard let artist else { return }
                navigator.contextTarget = .artist(artist)
            } label: {
                Image(systemName: "ellipsis")
                    .font(Typography.system(20))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Altre opzioni per l'artista")

            Button {
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(Typography.system(22))
                    .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            Spacer()

            PrimaryPlayButton(isPlaying: isPlayingThisArtist) {
                if isPlayingThisArtist {
                    player.pause()
                } else if player.shuffleEnabled {
                    player.playShuffled(songs: topSongs, context: context)
                } else {
                    player.play(songs: topSongs, startAt: 0, context: context)
                }
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 4)
        .padding(.bottom, 20)
    }

    private var isPlayingThisArtist: Bool {
        player.isPlaying && player.context.kind == .artist && player.context.id == artistId
    }

    private var context: PlaybackContext {
        PlaybackContext(kind: .artist, title: name, id: artistId)
    }

    // MARK: Brani più ascoltati

    @ViewBuilder
    private var popularSongs: some View {
        if !topSongs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Popolari")
                    .font(Typography.sectionHeader)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .padding(.horizontal, Theme.Metric.screenPadding)

                let visible = isShowingAllTopSongs ? topSongs : Array(topSongs.prefix(5))
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, song in
                    SongRow(
                        song: song,
                        style: .ranked(index + 1),
                        isCurrent: player.currentSong?.id == song.id,
                        onTap: { player.play(songs: topSongs, startAt: index, context: context) },
                        onMenu: { songMenuTarget = song },
                        secondaryOverride: stats.plays[song.id].map { $0.formatted(.number) },
                        select: SongSelect(list: "artist:" + artistId, row: index, songs: { topSongs })
                    )
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .swipeToQueue(song)
                }

                if topSongs.count > 5 {
                    Button {
                        withAnimation(Theme.Motion.content) { isShowingAllTopSongs.toggle() }
                    } label: {
                        Text(isShowingAllTopSongs ? "Mostra meno" : "Vedi altro")
                            .font(Typography.button)
                            .foregroundStyle(Theme.Color.textSecondary)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.top, 4)
                    }
                    .buttonStyle(.hand)
                }
            }
            .padding(.bottom, Theme.Metric.sectionSpacing)
        }
    }

    // MARK: Discografia

    @ViewBuilder
    private var discography: some View {
        if !fullAlbums.isEmpty {
            albumShelf(t("Album"), albums: fullAlbums)
        }
        if !singles.isEmpty {
            albumShelf(t("Singoli e EP"), albums: singles)
        }
        if !compilations.isEmpty {
            albumShelf(t("Compilation"), albums: compilations)
        }
        if !appearsOn.isEmpty {
            albumShelf(t("Appare in"), albums: appearsOn, showsArtist: true)
        }
    }

    private func albumShelf(_ title: String, albums: [Album], showsArtist: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title) {
                if !showsArtist, albums.count > 6 {
                    NavigationLink(value: Route.artistDiscography(id: artistId, name: name)) {
                        Text("Mostra tutto")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
            }
            Shelf(items: Array(albums.prefix(12))) { album in
                NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                    ShelfCard(
                        coverArt: album.coverArt,
                        title: album.name,
                        subtitle: showsArtist ? album.artist : album.year.map(String.init)
                    )
                }
                .buttonStyle(PressableButtonStyle(scale: 0.97))
                .collectionContextMenu(.album(album), in: navigator)
            }
        }
        .padding(.bottom, Theme.Metric.sectionSpacing)
    }

    // MARK: Informazioni

    @ViewBuilder
    private var about: some View {
        if !stats.photos.isEmpty || stats.bio?.isEmpty == false {
            ArtistAboutCard(stats: stats) { isAboutOpen = true }
                .padding(.bottom, Theme.Metric.sectionSpacing)
        } else if let biography = info?.biography?.strippingHTML, !biography.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("Informazioni")

                Text(biography)
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineSpacing(3)
                    .lineLimit(isBiographyExpanded ? nil : 4)
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .desktopCursor(.hand)
                    .onTapGesture {
                        withAnimation(Theme.Motion.content) { isBiographyExpanded.toggle() }
                    }
            }
            .padding(.bottom, Theme.Metric.sectionSpacing)
        }
    }

    // MARK: Artisti simili

    @ViewBuilder
    private var similarArtists: some View {
        let similar = info?.similar ?? []
        if !similar.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(session.isRuscello ? "Ai fan piace anche" : "Ti potrebbero piacere")
                Shelf(items: similar) { other in
                    NavigationLink(value: Route.artist(id: other.id, name: other.name)) {
                        ShelfCard(
                            coverArt: other.coverArt,
                            title: other.name,
                            subtitle: t("Artista"),
                            remoteURL: session.isRuscello ? other.imageURL : nil,
                            artistId: session.isRuscello && other.imageURL != nil ? nil : other.id,
                            isCircular: true,
                            placeholderSymbol: "person.fill"
                        )
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.97))
                    .collectionContextMenu(.artist(other), in: navigator)
                }
            }
            .padding(.bottom, Theme.Metric.sectionSpacing)
        }
    }

    // MARK: Caricamento

    private func load() async {
        guard let client = session.client else { return }

        let loaded = try? await client.artist(id: artistId)
        artist = loaded

        async let infoTask = try? client.artistInfo(id: artistId)
        async let topTask = try? client.topSongs(
            artist: loaded?.name ?? placeholderName,
            id: session.isRuscello ? artistId : nil,
            limit: session.isRuscello ? 50 : 20
        )
        if let ruscello = session.ruscello {
            // gli ascolti di Spotify al massimo 1,5 s: dopo la pagina si mostra senza
            let id = artistId
            let statsTask = Task { try? await ruscello.artistStats(id) }
            let first = await withTaskGroup(of: ArtistStats?.self) { group in
                group.addTask { await statsTask.value }
                group.addTask { try? await Task.sleep(for: .seconds(1.5)); return nil }
                let winner = await group.next() ?? nil
                group.cancelAll()
                return winner
            }
            if let first {
                stats = first
            } else {
                Task { if let late = await statsTask.value { stats = late } }
            }
        }

        info = await infoTask ?? nil
        var top = await topTask ?? []
        if session.isRuscello {
            featured = top
            top = Array(top.prefix(10))
        }

        // Se il server non conosce i brani più ascoltati, si ripiega sulle tracce
        // dei suoi album, così la sezione non resta vuota.
        if top.isEmpty, let first = loaded?.albums.first,
           let album = try? await client.album(id: first.id) {
            top = album.tracks
        }
        topSongs = top
        isReady = true

        if let cached = DominantColorCache.shared.cached(for: loaded?.coverArt) {
            tint = cached
        } else if let resolved = await DominantColorCache.shared.resolve(
            key: loaded?.coverArt,
            url: client.coverArtURL(loaded?.coverArt, size: 120)
        ) {
            tint = resolved
        }
    }
}

/// Foto dell'artista: alcune arrivano da un URL esterno, altre dalla copertina del server.
struct ArtistPhoto: View {

    let url: URL?
    let tint: Color

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [tint, Theme.Color.base],
                startPoint: .top,
                endPoint: .bottom
            )

            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "person.fill")
                            .font(Typography.system(64))
                            .foregroundStyle(Theme.Color.textTertiary)
                    }
                }
            } else {
                Image(systemName: "person.fill")
                    .font(Typography.system(64))
                    .foregroundStyle(Theme.Color.textTertiary)
            }
        }
    }
}

extension String {
    /// Le biografie di alcuni servizi arrivano con tag HTML e un rimando finale: si ripuliscono.
    var strippingHTML: String {
        replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
