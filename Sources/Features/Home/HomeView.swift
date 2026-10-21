import SwiftUI

/// Home: barra con avatar e filtri, griglia di accessi rapidi, poi gli scaffali orizzontali.
struct HomeView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var navigator: Navigator

    @StateObject private var model = HomeViewModel()
    @State private var filter: HomeFilter = .all
    @State private var ygFilter: YGHomeFilter = .all
    /// Quanto è stata scorsa la pagina: la barra in alto si opacizza salendo.
    @State private var scrollOffset: CGFloat = 0
    @Environment(\.desktopMainWidth) private var mainWidth

    enum HomeFilter: String, CaseIterable, Identifiable {
        case all = "Tutti"
        case music = "Musica"
        case mixes = "Mix"

        var id: String { rawValue }
    }

    var body: some View {
        ZStack(alignment: .top) {
            background

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Metric.sectionSpacing) {
                    // Lo spazio lasciato libero corrisponde all'altezza della barra sovrapposta.
                    Color.clear.frame(height: 52)

                    if connectivity.isOffline {
                        offlineContent
                    } else if session.isRuscello {
                        YGHomeContent(filter: ygFilter)
                    } else if model.isLoading && model.quickPicks.isEmpty {
                        HomeSkeleton()
                    } else {
                        content
                    }
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)
            // Senza collegamento il gesto di aggiornamento lascerebbe solo una
            // rotellina che gira a vuoto: si disattiva.
            .refreshable {
                guard !connectivity.isOffline, !session.isRuscello else { return }
                await model.load(client: session.client)
            }
            .scrollDisabled(connectivity.isOffline && downloads.collections.isEmpty)

            topBar
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard !session.isRuscello else { return }
            await model.loadIfNeeded(client: session.client)
        }
        #if DEBUG
        .onChange(of: model.quickPicks.count) { _, count in
            if DebugAutoLogin.opensCollectionMenu, count > 0, navigator.contextTarget == nil {
                navigator.contextTarget = .album(model.quickPicks[0])
            }
        }
        #endif
    }

    // MARK: Sfondo

    /// Fondo uniforme, senza velature in cima.
    private var background: some View {
        Theme.Color.base.ignoresSafeArea()
    }

    // MARK: Barra superiore

    private var topBar: some View {
        HStack(spacing: 10) {
            // sul Mac il profilo è nella barra in alto
            if !Platform.isDesktop {
                Button {
                    withAnimation(Theme.Motion.sheet) { navigator.isSideMenuOpen = true }
                } label: {
                    ProfileAvatar(name: session.username, size: 32)
                }
                .buttonStyle(.hand)
                .accessibilityLabel("Profilo e impostazioni")
            }

            if session.isRuscello {
                ForEach(YGHomeFilter.allCases) { option in
                    FilterChip(title: t(option.rawValue), isSelected: ygFilter == option) {
                        withAnimation(Theme.Motion.control) { ygFilter = option }
                    }
                }
            } else {
                ForEach(HomeFilter.allCases) { option in
                    FilterChip(title: t(option.rawValue), isSelected: filter == option) {
                        withAnimation(Theme.Motion.control) { filter = option }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .frame(height: 52)
        .background(
            Theme.Color.base
                .opacity(min(1, max(0, scrollOffset / 60)))
                .ignoresSafeArea(edges: .top)
        )
    }

    // MARK: Senza collegamento al server

    /// Quando il server non risponde resta solo ciò che è già sul telefono.
    @ViewBuilder
    private var offlineContent: some View {
        if downloads.collections.isEmpty {
            // Senza nulla da mostrare il messaggio sta al centro dello schermo,
            // non appeso in alto.
            VStack(spacing: 14) {
                Image(systemName: "wifi.slash")
                    .font(Typography.system(40))
                    .foregroundStyle(Theme.Color.textTertiary)
                Text("Non riesco a raggiungere il server")
                    .font(Typography.system(19, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .multilineTextAlignment(.center)
                Text("Controlla la connessione. Gli album e le playlist che scarichi restano ascoltabili anche senza rete.")
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .multilineTextAlignment(.center)

                Button {
                    Task { await connectivity.check() }
                } label: {
                    Text(connectivity.isChecking ? "Riprovo…" : "Riprova")
                        .font(Typography.button)
                        .foregroundStyle(Theme.Color.onAccent)
                        .padding(.horizontal, 26)
                        .frame(height: 44)
                        .background(Capsule().fill(Theme.Color.accentBright))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.97))
                .disabled(connectivity.isChecking)
                .padding(.top, 6)
            }
            .padding(.horizontal, 36)
            .frame(maxWidth: .infinity)
            .frame(height: UIScreen.main.bounds.height * 0.62)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mentre non sei in linea")
                        .font(Typography.sectionHeader)
                        .foregroundStyle(Theme.Color.textPrimary)
                    Text("Puoi ascoltare quello che hai scaricato.")
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .padding(.horizontal, Theme.Metric.screenPadding)

                LazyVGrid(
                    columns: quickPickColumns(mainWidth),
                    spacing: 8
                ) {
                    ForEach(downloads.collections) { collection in
                        NavigationLink(value: offlineRoute(for: collection)) {
                            HStack(spacing: 8) {
                                Artwork(
                                    coverArt: collection.coverArt,
                                    size: Theme.Metric.quickPickArtwork,
                                    cornerRadius: 4,
                                    placeholderSymbol: collection.kind == .album ? "music.note" : "music.note.list"
                                )
                                Text(collection.title)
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
                    }
                }
                .padding(.horizontal, Theme.Metric.screenPadding)
            }
        }
    }

    private func offlineRoute(for collection: DownloadedCollection) -> Route {
        switch collection.kind {
        case .album: return .album(id: collection.id, title: collection.title)
        case .playlist: return .playlist(id: collection.id, name: collection.title)
        case .liked: return .likedSongs
        }
    }

    // MARK: Contenuto

    /// Con il tema a griglia le sezioni mostrano quattro elementi in due colonne.
    private var isGrid: Bool { Theme.layout.home == .grid }

    @ViewBuilder
    private var content: some View {
        if filter != .mixes {
            quickPicksGrid
        }

        if filter != .music, !model.mixes.isEmpty {
            shelf(title: t("Fatti per te")) {
                Shelf(items: model.mixes, asGrid: isGrid) { mix in
                    NavigationLink(value: Route.mix(mix)) {
                        MixCard(mix: mix)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.97))
                }
            }
        }

        if filter != .mixes {
            if !model.recentlyPlayed.isEmpty {
                albumShelf(
                    t("Ascoltati di recente"),
                    albums: model.recentlyPlayed,
                    showAll: .albumCollection(title: "Ascoltati di recente", type: "recent", genre: nil)
                )
            }

            if !model.mostPlayed.isEmpty {
                albumShelf(
                    t("Torna ad ascoltare"),
                    albums: model.mostPlayed,
                    showAll: .albumCollection(title: "Torna ad ascoltare", type: "frequent", genre: nil)
                )
            }

            if !model.favouriteArtists.isEmpty {
                shelf(title: t("I tuoi artisti preferiti")) {
                    Shelf(items: model.favouriteArtists, asGrid: isGrid) { artist in
                        NavigationLink(value: Route.artist(id: artist.id, name: artist.name)) {
                            ShelfCard(
                                coverArt: artist.coverArt,
                                title: artist.name,
                                subtitle: t("Artista"),
                                artistId: artist.id,
                                isCircular: true,
                                placeholderSymbol: "person.fill"
                            )
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.97))
                        .collectionContextMenu(.artist(artist), in: navigator)
                    }
                }
            }

            if !model.recentlyAdded.isEmpty {
                albumShelf(
                    t("Aggiunti di recente"),
                    albums: model.recentlyAdded,
                    showAll: .albumCollection(title: "Aggiunti di recente", type: "newest", genre: nil)
                )
            }

            ForEach(model.genreShelves, id: \.genre) { shelfData in
                albumShelf(
                    t("Il meglio di %@", shelfData.genre),
                    albums: shelfData.albums,
                    showAll: .albumCollection(
                        title: shelfData.genre,
                        type: "byGenre",
                        genre: shelfData.genre
                    )
                )
            }
        }
    }

    /// Griglia 2×4 in cima alla Home: riquadri bassi con copertina a sinistra e titolo accanto.
    private var quickPicksGrid: some View {
        LazyVGrid(
            columns: quickPickColumns(mainWidth),
            spacing: 8
        ) {
            ForEach(model.quickPicks) { album in
                NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                    QuickPickTile(album: album)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.97))
                .collectionContextMenu(.album(album), in: navigator)
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
    }

    @ViewBuilder
    private func albumShelf(_ title: String, albums: [Album], showAll: Route?) -> some View {
        shelf(title: title, showAll: showAll) {
            Shelf(items: albums, asGrid: isGrid) { album in
                NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                    ShelfCard(
                        coverArt: album.coverArt,
                        title: album.name,
                        subtitle: album.artist,
                        playAlbumId: album.id
                    )
                }
                .buttonStyle(PressableButtonStyle(scale: 0.97))
                .collectionContextMenu(.album(album), in: navigator)
            }
        }
    }

    @ViewBuilder
    private func shelf<Content: View>(
        title: String,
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

/// Riquadro della griglia in cima: copertina quadrata a sinistra, titolo a destra.
struct QuickPickTile: View {

    let album: Album

    var body: some View {
        HStack(spacing: 8) {
            Artwork(coverArt: album.coverArt, size: Theme.Metric.quickPickArtwork, cornerRadius: 4)
            Text(album.name)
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
}

/// Card di un mix: copertina con fascia colorata in basso e nome del mix.
struct MixCard: View {

    let mix: Mix

    @Environment(\.shelfCardSize) private var containerSize

    private var side: CGFloat { containerSize ?? Theme.Metric.shelfCard }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MixArtwork(mix: mix, size: side)
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)

            Text(t(mix.subtitle))
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(2)
                .frame(width: side, alignment: .leading)
        }
        .frame(width: side)
        .desktopCard(side: side)
    }
}

/// Copertina di un mix con la fascia colorata e il nome in basso.
struct MixArtwork: View {

    let mix: Mix
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .bottom) {
            Artwork(coverArt: mix.coverArt, size: size, cornerRadius: Theme.Metric.artworkRadius)

            Text(mix.title.uppercased())
                .font(Typography.system(max(6, size * 0.09), .heavy))
                .foregroundStyle(Color.readable(onHex: mix.tintHex))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, size * 0.055)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: size * 0.23)
                .background(Color(hex: mix.tintHex))
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.artworkRadius, style: .continuous))
    }
}

/// Foto profilo dell'utente (SSO Authentik su Ruscello) con fallback all'iniziale.
struct ProfileAvatar: View {

    @EnvironmentObject private var session: AppSession

    let name: String
    var url: URL? = nil
    var size: CGFloat = 32

    private var targetURL: URL? {
        url ?? (name.localizedCaseInsensitiveCompare(session.username) == .orderedSame ? session.avatarURL : nil)
    }

    var body: some View {
        Group {
            if let targetURL {
                AsyncImage(url: targetURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: size, height: size)
                            .clipShape(Circle())
                    case .failure, .empty:
                        fallback
                    @unknown default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
    }

    private var fallback: some View {
        ZStack {
            Circle().fill(Color(hex: 0x535353))
            Text(initial)
                .font(Typography.system(size * 0.45, .semibold))
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .frame(width: size, height: size)
    }

    private var initial: String {
        String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
    }
}

/// Contenuto finto mostrato durante il primo caricamento, così la pagina non appare vuota.
struct HomeSkeleton: View {

    @State private var pulse = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.sectionSpacing) {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                ForEach(0..<6, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Theme.Color.textPrimary.opacity(0.08))
                        .frame(height: Theme.Metric.quickPickArtwork)
                }
            }
            .padding(.horizontal, Theme.Metric.screenPadding)

            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 14) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Theme.Color.textPrimary.opacity(0.08))
                        .frame(width: 180, height: 20)
                        .padding(.horizontal, Theme.Metric.screenPadding)

                    if Theme.layout.home == .grid {
                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: Theme.Metric.cardSpacing), GridItem(.flexible())],
                            spacing: 18
                        ) {
                            ForEach(0..<4, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Theme.Color.textPrimary.opacity(0.08))
                                    .aspectRatio(1, contentMode: .fit)
                            }
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                    } else {
                        // Le tre card sono più larghe dello schermo: senza scorrimento
                        // orizzontale allargherebbero la pagina e la sposterebbero di lato.
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Theme.Metric.cardSpacing) {
                                ForEach(0..<3, id: \.self) { _ in
                                    VStack(alignment: .leading, spacing: 8) {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(Theme.Color.textPrimary.opacity(0.08))
                                            .frame(width: Theme.Metric.shelfCard, height: Theme.Metric.shelfCard)
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(Theme.Color.textPrimary.opacity(0.08))
                                            .frame(width: 110, height: 12)
                                    }
                                }
                            }
                            .padding(.horizontal, Theme.Metric.screenPadding)
                        }
                        .scrollDisabled(true)
                    }
                }
            }
        }
        .opacity(pulse ? 0.55 : 1)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityHidden(true)
    }
}

/// Riporta lo scorrimento verticale al contenitore, per far reagire barre e gradienti.
struct ScrollOffsetReader: View {

    static let space = "scroll"
    @Binding var offset: CGFloat

    var body: some View {
        GeometryReader { proxy in
            Color.clear.preference(
                key: ScrollOffsetKey.self,
                value: -proxy.frame(in: .named(Self.space)).minY
            )
        }
        .onPreferenceChange(ScrollOffsetKey.self) { value in
            offset = value
        }
    }
}

struct ScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
