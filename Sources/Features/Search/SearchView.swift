import SwiftUI

/// Cerca. Ha due stati, come nell'originale: la pagina di partenza con i generi
/// da sfogliare, e la modalità di ricerca vera e propria, che oscura tutto,
/// nasconde la barra inferiore e mostra le ricerche recenti.
struct SearchView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var connectivity: Connectivity

    @StateObject private var model = SearchViewModel()
    @ObservedObject private var layout = DesktopLayout.shared
    /// Percorso di navigazione della scheda Cerca, per spingere le pagine
    /// direttamente senza passare dal coordinatore e dalla sua attesa.
    @State private var isSearching = false
    @State private var scope: SearchScope = .all
    @State private var songMenuTarget: Song?
    @FocusState private var isFieldFocused: Bool

    enum SearchScope: String, CaseIterable, Identifiable {
        case all = "Tutti"
        case songs = "Brani"
        case artists = "Artisti"
        case albums = "Album"
        case playlists = "Playlist"

        var id: String { rawValue }
    }

    var body: some View {
        Group {
            if Platform.isDesktop { desktopContent } else { phoneContent }
        }
        .toolbar(.hidden, for: .navigationBar)
        // La tastiera copre il contenuto invece di spingerlo: così la barra
        // inferiore resta ferma al suo posto sotto di essa.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .animation(Theme.Motion.control, value: isSearching)
        .task {
            model.client = session.client
            model.ruscello = session.ruscello
            model.typingDelayMs = max(280, session.me?.searchTypingMs ?? 280)
            await model.loadBrowse()
        }

        #if DEBUG
        .onAppear {
            if DebugAutoLogin.initialOverlay == "search" {
                isSearching = true
                isFieldFocused = true
            }
        }
        #endif
        .slideUpSheet(item: $songMenuTarget, heightRatio: 0.62) { SongActionSheet(song: $0) }
    }

    /// Sul Mac il campo è nella barra in alto (`DesktopLayout.query`): qui solo
    /// i generi da sfogliare, o i filtri e i risultati (`Search.svelte`, `layout.desktop`).
    private var desktopContent: some View {
        VStack(spacing: 0) {
            if model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                browseContent.padding(.top, 16)
            } else {
                scopeChips
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.vertical, 16)
                resultsContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.Color.base)
        .onAppear { model.query = layout.query }
        .onChange(of: layout.query) { _, text in model.query = text }
    }

    private var phoneContent: some View {
        ZStack(alignment: .top) {
            Theme.Color.base.ignoresSafeArea()

            // La modalità di sfoglia resta sotto, così quando la ricerca si
            // chiude non c'è mai un fotogramma vuoto: la ricerca si dissolve
            // scendendo di poco, come la ricerca nei Brani preferiti, e sotto
            // c'è già la pagina.
            VStack(spacing: 0) {
                browseHeader
                browseContent
            }
            .opacity(isSearching ? 0 : 1)
            .allowsHitTesting(!isSearching)

            // Il livello di ricerca resta sempre nell'albero e si mostra con
            // opacità e spostamento espliciti: una transizione di inserimento
            // e rimozione qui non partiva, e la chiusura era di colpo.
            VStack(spacing: 0) {
                searchingHeader
                if model.query.isEmpty {
                    recentList
                } else {
                    resultsContent
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Theme.Color.black.ignoresSafeArea())
            .opacity(isSearching ? 1 : 0)
            .offset(y: isSearching ? 0 : 16)
            .allowsHitTesting(isSearching)
        }
    }

    // MARK: Pagina di partenza

    private var browseHeader: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(Theme.Motion.sheet) { navigator.isSideMenuOpen = true }
                } label: {
                    ProfileAvatar(name: session.username, size: 32)
                }
                .buttonStyle(.hand)
                .accessibilityLabel("Profilo e impostazioni")

                Text("Cerca")
                    .font(Typography.title)
                    .foregroundStyle(Theme.Color.textPrimary)

                Spacer(minLength: 0)
            }

            // Campo bianco pieno: è l'elemento più riconoscibile della pagina.
            Button {
                withAnimation(.easeInOut(duration: 0.22)) { isSearching = true }
                isFieldFocused = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(Typography.system(18, .semibold))
                    Text("Cosa vuoi ascoltare?")
                        .font(Typography.system(15, .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.Color.base)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.Color.textPrimary))
            }
            .buttonStyle(.hand)
            .accessibilityIdentifier("search.open")
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var browseContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Sfoglia tutto")
                    .font(Typography.sectionHeader)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .padding(.horizontal, Theme.Metric.screenPadding)

                LazyVGrid(
                    columns: Platform.isDesktop
                        ? [GridItem(.adaptive(minimum: 150), spacing: 12)]
                        : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                    spacing: 12
                ) {
                    ForEach(model.genres) { genre in
                        NavigationLink(value: Route.genre(name: genre.value)) {
                            BrowseTile(title: genre.value)
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.97))
                    }
                }
                .padding(.horizontal, Theme.Metric.screenPadding)

                if model.genres.isEmpty {
                    EmptyStateView(
                        symbol: connectivity.isOffline ? "wifi.slash" : "square.grid.2x2",
                        title: connectivity.isOffline ? "Non sei in linea" : "Nessun genere da sfogliare",
                        message: connectivity.isOffline
                            ? "La ricerca ha bisogno del server. Quello che hai scaricato resta nella tua libreria."
                            : nil
                    )
                    .padding(.top, 60)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, MainTabView.bottomContentInset)
        }
    }

    // MARK: Modalità ricerca

    private var searchingHeader: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(Typography.system(16, .semibold))
                        .foregroundStyle(Theme.Color.textSecondary)

                    TextField(
                        "",
                        text: $model.query,
                        prompt: Text("Cosa vuoi ascoltare?").foregroundStyle(Theme.Color.textSecondary)
                    )
                    .font(Typography.system(15))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .tint(Theme.Color.accent)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isFieldFocused)
                    .accessibilityIdentifier("search.field")

                    if !model.query.isEmpty {
                        Button {
                            model.query = ""
                            isFieldFocused = true
                        } label: {
                            Image(systemName: "xmark")
                                .font(Typography.system(13, .semibold))
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                        .accessibilityLabel("Cancella la ricerca")
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Capsule().fill(Theme.Color.surfaceHighlight))

                Button("Annulla") {
                    isFieldFocused = false
                    // Chiusura morbida: prima si abbassa la tastiera, poi la
                    // pagina torna alla modalità di sfoglia con dissolvenza.
                    withAnimation(.easeInOut(duration: 0.25)) { isSearching = false }
                    // Il testo si svuota a dissolvenza finita: altrimenti il
                    // campo tornava vuoto mentre i risultati erano ancora lì.
                    Task {
                        try? await Task.sleep(for: .milliseconds(300))
                        if !isSearching { model.query = "" }
                    }
                }
                .font(Typography.system(16))
                .foregroundStyle(Theme.Color.textPrimary)
            }

            if !model.query.isEmpty {
                scopeChips.transition(.opacity)
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    private var scopeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchScope.allCases) { option in
                    FilterChip(title: t(option.rawValue), isSelected: scope == option) {
                        withAnimation(Theme.Motion.control) { scope = option }
                    }
                }
            }
        }
    }

    /// Elenco dei contenuti aperti di recente, con il pulsante per salvarli
    /// e quello per toglierli dalla cronologia.
    private var recentList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if model.recentItems.isEmpty {
                    EmptyStateView(
                        symbol: "clock.arrow.circlepath",
                        title: "Nessuna ricerca recente",
                        message: "Quello che apri dalla ricerca comparirà qui."
                    )
                    .padding(.top, 70)
                } else {
                    HStack {
                        Text("Ricerche recenti")
                            .font(Typography.system(22, .bold))
                            .foregroundStyle(Theme.Color.textPrimary)
                        Spacer()
                        Button("Cancella") { model.clearRecents() }
                            .font(Typography.caption)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.bottom, 8)

                    ForEach(model.recentItems) { item in
                        RecentSearchRow(
                            item: item,
                            onOpen: { open(item) },
                            onRemove: { model.removeRecent(item) }
                        )
                    }
                }
            }
            .padding(.top, 6)
            .padding(.bottom, MainTabView.bottomContentInset)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func open(_ item: RecentSearchItem) {
        push(item.route)
        // L'elenco si riordina a transizione finita: farlo nello stesso
        // istante della spinta rimescolava la lista sotto e la pagina
        // arrivava senza animazione.
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            model.remember(item)
        }
    }

    /// Spinge la pagina nello stack della ricerca con la transizione di
    /// sistema. La ricerca resta a fuoco sotto: tornando indietro si ritrova
    /// il campo e i risultati com'erano, come nell'originale. Prima si
    /// chiudeva la ricerca e si aspettava: in quel vuoto si vedeva la pagina
    /// di sfoglia, e la pagina arrivava senza animazione.
    private func push(_ route: Route) {
        isFieldFocused = false
        navigator.open(route)
    }

    // MARK: Risultati

    private var resultsContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if model.isSearching && !model.hasResults {
                    ProgressView()
                        .tint(Theme.Color.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else if model.hasSearched && !model.hasResults {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: "Nessun risultato per \"\(model.query)\"",
                        message: "Controlla l'ortografia o prova con altre parole."
                    )
                    .padding(.top, 60)
                } else {
                    if scope == .all, let top = model.topResult {
                        Text("Risultato principale")
                            .font(Typography.sectionHeader)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.bottom, 10)

                        TopResultCard(result: top, onOpen: { recordTopResult(top) }, push: push)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.bottom, 24)
                    }

                    if scope == .all || scope == .songs {
                        resultSection("Brani", isVisible: !model.songs.isEmpty) {
                            let visibleSongs = Array(model.songs.prefix(scope == .all ? 4 : model.songs.count))
                            ForEach(Array(visibleSongs.enumerated()), id: \.element.id) { index, song in
                                SongRow(
                                    song: song,
                                    isCurrent: player.currentSong?.id == song.id,
                                    onTap: { playSongs(from: index) },
                                    onMenu: { songMenuTarget = song },
                                    select: SongSelect(list: scope == .all ? "search-top" : "search-all", row: index, songs: { visibleSongs })
                                )
                                .padding(.horizontal, Theme.Metric.screenPadding)
                            }
                        }
                    }

                    if scope == .all || scope == .artists {
                        resultSection("Artisti", isVisible: !model.artists.isEmpty) {
                            ForEach(model.artists.prefix(scope == .all ? 4 : model.artists.count)) { artist in
                                Button {
                                    model.remember(RecentSearchItem(artist: artist))
                                    push(.artist(id: artist.id, name: artist.name))
                                } label: {
                                    ResultRow(
                                        coverArt: artist.coverArt,
                                        title: artist.name,
                                        subtitle: t("Artista"),
                                        artistId: artist.id,
                                        isCircular: true,
                                        placeholderSymbol: "person.fill"
                                    )
                                }
                                .buttonStyle(.hand)
                                .collectionContextMenu(.artist(artist), in: navigator)
                            }
                        }
                    }

                    if scope == .all || scope == .albums {
                        resultSection("Album", isVisible: !model.albums.isEmpty) {
                            ForEach(model.albums.prefix(scope == .all ? 4 : model.albums.count)) { album in
                                Button {
                                    model.remember(RecentSearchItem(album: album))
                                    push(.album(id: album.id, title: album.name))
                                } label: {
                                    ResultRow(
                                        coverArt: album.coverArt,
                                        title: album.name,
                                        subtitle: t("Album • %@", album.artist ?? "")
                                    )
                                }
                                .buttonStyle(.hand)
                                .collectionContextMenu(.album(album), in: navigator)
                            }
                        }
                    }

                    if scope == .all || scope == .playlists {
                        resultSection("Playlist", isVisible: !model.playlists.isEmpty) {
                            ForEach(model.playlists.prefix(scope == .all ? 4 : model.playlists.count)) { playlist in
                                // un mix fatto per l'utente: la sua pagina è quella del mix, e non va fra le ricerche recenti
                                let mix = model.foundMixes[playlist.id]
                                Button {
                                    if let mix {
                                        push(.mix(mix.asMix))
                                    } else {
                                        model.remember(RecentSearchItem(playlist: playlist))
                                        push(.playlist(id: playlist.id, name: playlist.name))
                                    }
                                } label: {
                                    ResultRow(
                                        coverArt: playlist.coverArt,
                                        title: playlist.name,
                                        subtitle: mix != nil
                                            ? t("Playlist • %@", "yG Music")
                                            : playlist.id.hasPrefix("dp-")
                                            ? "Playlist • Deezer"
                                            : tCount(playlist.songCount ?? 0, one: "Playlist • 1 brano", many: "Playlist • %lld brani"),
                                        placeholderSymbol: "music.note.list"
                                    )
                                }
                                .buttonStyle(.hand)
                                .collectionContextMenu(mix.map { .mix($0) } ?? .playlist(playlist), in: navigator)
                            }
                        }
                    }
                }
            }
            .padding(.top, 6)
            .padding(.bottom, MainTabView.bottomContentInset)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    @ViewBuilder
    private func resultSection<Content: View>(
        _ title: String,
        isVisible: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if isVisible {
            VStack(alignment: .leading, spacing: 4) {
                if scope == .all {
                    Text(t(title))
                        .font(Typography.sectionHeader)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.bottom, 6)
                }
                content()
            }
            .padding(.bottom, 20)
        }
    }

    private func recordTopResult(_ top: SearchTopResult) {
        switch top {
        case .artist(let artist): model.remember(RecentSearchItem(artist: artist))
        case .album(let album): model.remember(RecentSearchItem(album: album))
        case .song(let song): model.remember(RecentSearchItem(song: song))
        case .mix: break
        }
        isFieldFocused = false
    }

    private func playSongs(from index: Int) {
        model.remember(RecentSearchItem(song: model.songs[index]))
        // con Autoplay (Ruscello) la coda è il solo brano scelto: dopo arrivano i simili,
        // non gli altri risultati, che hanno solo il titolo parecchio uguale
        let alone = session.isRuscello && player.autoplayEnabled
        player.play(
            songs: alone ? [model.songs[index]] : model.songs,
            startAt: alone ? 0 : index,
            context: PlaybackContext(kind: .search, title: t("\"%@\" nella ricerca", model.query), id: nil)
        )
    }
}

/// Riga della cronologia: copertina, titolo, tipo, salva e rimuovi.
struct RecentSearchRow: View {

    @EnvironmentObject private var library: LibraryStore

    let item: RecentSearchItem
    let onOpen: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if item.kind == .artist {
                    ArtistAvatar(artistId: item.id, size: Theme.Metric.rowArtwork)
                } else {
                    Artwork(
                        coverArt: item.coverArt,
                        size: Theme.Metric.rowArtwork,
                        placeholderSymbol: item.kind.placeholderSymbol
                    )
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                onRemove()
            } label: {
                Image(systemName: "xmark")
                    .font(Typography.system(14))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(width: 34, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hand)
            .accessibilityLabel("Rimuovi \(item.title) dalle ricerche recenti")
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .desktopCursor(.hand)
        .onTapGesture(perform: onOpen)
    }
}

/// Ricorda quale copertina rappresenta ciascun genere, così scorrendo la griglia
/// avanti e indietro non si ripete la stessa richiesta.
@MainActor
final class GenreCoverCache: ObservableObject {

    static let shared = GenreCoverCache()

    @Published private(set) var covers: [String: String] = [:]
    private var pending: Set<String> = []

    func cover(for genre: String) -> String? { covers[genre] }

    func load(genre: String, client: SubsonicClient?) async {
        guard covers[genre] == nil, !pending.contains(genre), let client else { return }
        pending.insert(genre)
        defer { pending.remove(genre) }

        let albums = (try? await client.albumList(type: "byGenre", size: 1, genre: genre)) ?? []
        if let cover = albums.first?.coverArt {
            covers[genre] = cover
        }
    }
}

/// Riquadro colorato di un genere nella sezione "Sfoglia tutto",
/// con la copertina ruotata che sbuca dall'angolo in basso a destra.
struct BrowseTile: View {

    @EnvironmentObject private var session: AppSession
    @StateObject private var cache = GenreCoverCache.shared

    let title: String

    /// Tinte fisse assegnate in modo stabile a partire dal nome, così un genere
    /// ha sempre lo stesso colore fra un avvio e l'altro.
    private static let palette: [UInt32] = [
        0xE8115B, 0x1E3264, 0x148A08, 0x8D67AB, 0xE13300, 0x0D73EC, 0xBA5D07, 0x503750,
        0x477D95, 0x777777, 0xD84000, 0x27856A, 0xAF2896, 0x8C1932, 0xDC148C, 0x006450
    ]

    private var tint: Color {
        let hash = title.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return Color(hex: Self.palette[Int(hash % UInt32(Self.palette.count))])
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            tint

            Text(title)
                .font(Typography.system(15, .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(10)

            // Copertina inclinata che esce dall'angolo, come nei riquadri originali.
            Group {
                if let cover = cache.cover(for: title) {
                    Artwork(coverArt: cover, size: 62, cornerRadius: 2)
                } else {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color.black.opacity(0.28))
                        .frame(width: 62, height: 62)
                }
            }
            .shadow(color: .black.opacity(0.35), radius: 5, x: -2, y: 2)
            .rotationEffect(.degrees(25))
            .offset(x: 20, y: 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .frame(height: 100)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .task { await cache.load(genre: title, client: session.client) }
    }
}

/// Riquadro grande del "Risultato principale".
struct TopResultCard: View {

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var navigator: Navigator

    let result: SearchTopResult
    /// Chiamata prima di aprire, per registrare la voce fra le ricerche recenti.
    var onOpen: () -> Void = {}
    /// Spinge la pagina nello stack di chi ospita la card.
    var push: (Route) -> Void = { _ in }

    var body: some View {
        Button {
            onOpen()
            push(route)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                Group {
                    if case .artist(let artist) = result {
                        ArtistAvatar(artistId: artist.id, size: 92)
                    } else if case .mix(let mix) = result {
                        MixArtwork(mix: mix.asMix, size: 92)
                    } else {
                        Artwork(
                            coverArt: coverArt,
                            size: 92,
                            cornerRadius: Theme.Metric.artworkRadius,
                            placeholderSymbol: "music.note"
                        )
                    }
                }

                Text(title)
                    .font(Typography.system(22, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(t(subtitle))
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.Color.surface)
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
        .onRightClick {
            switch result {
            case .artist(let artist): navigator.contextTarget = .artist(artist)
            case .album(let album): navigator.contextTarget = .album(album)
            case .song(let song): DesktopLayout.shared.songMenu = song
            case .mix(let mix): navigator.contextTarget = .mix(mix)
            }
        }
    }

    private var isArtist: Bool {
        if case .artist = result { return true }
        return false
    }

    private var coverArt: String? {
        switch result {
        case .artist(let artist): return artist.coverArt
        case .album(let album): return album.coverArt
        case .song(let song): return song.coverArt
        case .mix(let mix): return mix.coverArt
        }
    }

    private var title: String {
        switch result {
        case .artist(let artist): return artist.name
        case .album(let album): return album.name
        case .song(let song): return song.title
        case .mix(let mix): return mix.title
        }
    }

    private var subtitle: String {
        switch result {
        case .artist: return t("Artista")
        case .album(let album): return t("Album • %@", album.artist ?? "")
        case .song(let song): return t("Brano • %@", song.artist ?? "")
        case .mix: return t("Playlist • %@", "yG Music")
        }
    }

    private var route: Route {
        switch result {
        case .artist(let artist): return .artist(id: artist.id, name: artist.name)
        case .album(let album): return .album(id: album.id, title: album.name)
        case .song(let song): return .album(id: song.albumId ?? "", title: song.album ?? song.title)
        case .mix(let mix): return .mix(mix.asMix)
        }
    }
}

/// Riga generica dei risultati: copertina, titolo, tipo.
struct ResultRow: View {

    let coverArt: String?
    let title: String
    let subtitle: String
    var remoteURL: URL? = nil
    var artistId: String? = nil
    var isCircular: Bool = false
    var placeholderSymbol: String = "music.note"

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let artistId {
                    ArtistAvatar(artistId: artistId, size: Theme.Metric.rowArtwork)
                } else {
                    Artwork(
                        coverArt: coverArt,
                        remoteURL: remoteURL,
                        size: Theme.Metric.rowArtwork,
                        isCircular: isCircular,
                        placeholderSymbol: placeholderSymbol
                    )
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(t(title))
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                Text(t(subtitle))
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, Theme.Metric.rowVerticalPadding)
        .contentShape(Rectangle())
    }
}

/// Messaggio mostrato quando una lista è vuota.
struct EmptyStateView: View {

    let symbol: String
    let title: String
    var message: String?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(Typography.system(34))
                .foregroundStyle(Theme.Color.textTertiary)
            Text(t(title))
                .font(Typography.system(17, .bold))
                .foregroundStyle(Theme.Color.textPrimary)
                .multilineTextAlignment(.center)
            if let message {
                Text(t(message))
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
    }
}
