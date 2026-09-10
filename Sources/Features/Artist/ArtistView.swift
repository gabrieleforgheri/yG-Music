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

    /// Altezza dell'immagine di testa a riposo.
    private let headerHeight: CGFloat = 340

    private var name: String { artist?.name ?? placeholderName }
    private var albums: [Album] {
        (artist?.albums ?? []).sorted { ($0.year ?? 0) > ($1.year ?? 0) }
    }
    private var singles: [Album] { albums.filter { ($0.songCount ?? 0) <= 3 } }
    private var fullAlbums: [Album] { albums.filter { ($0.songCount ?? 0) > 3 } }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    photoHeader
                    actionRow
                    popularSongs
                    discography
                    about
                    similarArtists
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)
            .ignoresSafeArea(edges: .top)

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

                Text(name)
                    .font(.system(size: 42, weight: .black))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .shadow(color: .black.opacity(0.5), radius: 8, y: 2)
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.bottom, 14)
            }
            .frame(width: proxy.size.width, height: headerHeight + stretch)
            .offset(y: -stretch)
        }
        .frame(height: headerHeight)
    }

    /// Solo l'immagine grande di `getArtistInfo2` è affidabile su Navidrome:
    /// `artistImageUrl` e le varianti ridotte possono rispondere con un errore.
    private var photoURL: URL? {
        guard let raw = info?.largeImageUrl ?? info?.mediumImageUrl else { return nil }
        return URL(string: raw)
    }

    // MARK: Azioni

    private var actionRow: some View {
        HStack(spacing: 18) {
            if let artist {
                PillButton(title: library.isFollowed(artist) ? "Segui già" : "Segui") {
                    library.toggleFollow(artist: artist)
                }
            }

            Menu {
                if let artist {
                    Button {
                        library.toggleFollow(artist: artist)
                    } label: {
                        Label(
                            library.isFollowed(artist) ? "Smetti di seguire" : "Segui",
                            systemImage: library.isFollowed(artist) ? "person.badge.minus" : "person.badge.plus"
                        )
                    }
                }
                Button {
                    player.addToQueue(topSongs)
                } label: {
                    Label("Aggiungi i popolari alla coda", systemImage: "list.bullet")
                }
                Button {
                    startRadio()
                } label: {
                    Label("Vai alla radio dell'artista", systemImage: "dot.radiowaves.left.and.right")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Altre opzioni per l'artista")

            Button {
                player.shuffleEnabled.toggle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 22))
                    .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            Spacer()

            PrimaryPlayButton(isPlaying: isPlayingThisArtist) {
                if isPlayingThisArtist {
                    player.pause()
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
                        onMenu: { songMenuTarget = song }
                    )
                    .padding(.horizontal, Theme.Metric.screenPadding)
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
                    .buttonStyle(.plain)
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
    }

    private func albumShelf(_ title: String, albums: [Album]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title)
            Shelf(items: albums) { album in
                NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                    ShelfCard(
                        coverArt: album.coverArt,
                        title: album.name,
                        subtitle: album.year.map(String.init)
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
        if let biography = info?.biography?.strippingHTML, !biography.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("Informazioni")

                Text(biography)
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineSpacing(3)
                    .lineLimit(isBiographyExpanded ? nil : 4)
                    .padding(.horizontal, Theme.Metric.screenPadding)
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
                SectionHeader("Ti potrebbero piacere")
                Shelf(items: similar) { other in
                    NavigationLink(value: Route.artist(id: other.id, name: other.name)) {
                        ShelfCard(
                            coverArt: other.coverArt,
                            title: other.name,
                            subtitle: t("Artista"),
                            artistId: other.id,
                            isCircular: true,
                            placeholderSymbol: "person.fill"
                        )
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.97))
                    .collectionContextMenu(.artist(other), in: navigator)
                }
            }
        }
    }

    /// Coda costruita sui brani più noti dell'artista e su quelli dei suoi simili.
    private func startRadio() {
        guard let client = session.client, let artist else { return }
        Task {
            var collected = topSongs
            if let info = try? await client.artistInfo(id: artist.id) {
                for similar in info.similar.prefix(6) {
                    collected.append(contentsOf: (try? await client.topSongs(artist: similar.name, limit: 5)) ?? [])
                }
            }
            var seen = Set<String>()
            let queue = collected.filter { seen.insert($0.id).inserted }.shuffled()
            guard !queue.isEmpty else { return }
            player.play(
                songs: queue,
                startAt: 0,
                context: PlaybackContext(kind: .radio, title: t("Radio di %@", artist.name), id: artist.id)
            )
        }
    }

    // MARK: Caricamento

    private func load() async {
        guard let client = session.client else { return }

        let loaded = try? await client.artist(id: artistId)
        artist = loaded

        async let infoTask = try? client.artistInfo(id: artistId)
        async let topTask = try? client.topSongs(artist: loaded?.name ?? placeholderName, limit: 20)

        info = await infoTask ?? nil
        var top = await topTask ?? []

        // Se il server non conosce i brani più ascoltati, si ripiega sulle tracce
        // dei suoi album, così la sezione non resta vuota.
        if top.isEmpty, let first = loaded?.albums.first,
           let album = try? await client.album(id: first.id) {
            top = album.tracks
        }
        topSongs = top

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
                            .font(.system(size: 64))
                            .foregroundStyle(Theme.Color.textTertiary)
                    }
                }
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: 64))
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
