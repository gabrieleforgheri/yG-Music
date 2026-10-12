import SwiftUI

/// La tua libreria: filtri per tipo, ordinamento, vista a lista o a griglia.
/// In cima resta sempre la voce dei brani preferiti.
struct LibraryView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var navigator: Navigator

    @State private var filter: LibraryFilter = .all
    @ObservedObject private var pins = PinsStore.shared
    /// Sul Mac, la playlist su cui stanno passando dei brani trascinati.
    @State private var dropTargetId: String?
    @AppStorage("librarySort") private var storedSort: String = LibrarySort.played.rawValue
    @ObservedObject private var recents = RecentsStore.shared
    /// "Cerca nella tua libreria": la lente apre il campo, valgono titolo e sottotitolo.
    @State private var query = ""
    @State private var isSearching = false
    @FocusState private var isSearchFocused: Bool
    /// Verso dell'ordinamento: si inverte toccando di nuovo la voce.
    @AppStorage("librarySortDescending") private var isDescending = true
    @AppStorage("libraryLayoutGrid") private var isGridLayout = false

    private var sort: LibrarySort {
        get { LibrarySort(rawValue: storedSort) ?? .played }
        nonmutating set { storedSort = newValue.rawValue }
    }
    private var layout: LibraryLayout {
        get { isGridLayout ? .grid : .list }
        nonmutating set { isGridLayout = newValue == .grid }
    }
    @State private var isSortPresented = false
    /// Sul Mac: la tendina "Ordina per" sotto il suo bottone.
    @State private var isDesktopSortOpen = false
    @State private var desktopSortFrame = CGRect.zero
    @State private var isCreatingPlaylist = false
    /// Quanto è stata scorsa la lista: serve a staccare l'intestazione.
    @State private var scrollOffset: CGFloat = 0
    @ObservedObject private var desktop = DesktopLayout.shared

    enum LibraryFilter: String, CaseIterable, Identifiable {
        case all = "Tutto"
        case downloaded = "Scaricati"
        case playlists = "Playlist"
        case artists = "Artisti"
        case albums = "Album"

        var id: String { rawValue }

        /// In inglese i filtri vanno al plurale, in italiano no: due voci di
        /// elenco che in italiano coincidono con il nome del tipo.
        var localizationKey: String {
            switch self {
            case .playlists: return "filtro playlist"
            case .albums: return "filtro album"
            default: return rawValue
            }
        }
    }

    enum LibrarySort: String, CaseIterable, Identifiable {
        /// Come Spotify: prima quello che si è appena ascoltato su questo telefono.
        case played = "Recenti"
        case recent = "Aggiunti di recente"
        case alphabetical = "Ordine alfabetico"
        case creator = "Autore"

        var id: String { rawValue }
    }

    enum LibraryLayout { case list, grid }

    var body: some View {
        if Platform.isDesktop {
            desktopBody
                // le scorciatoie ⌥⇧0/1/3/4 scelgono il filtro
                .onReceive(DesktopLayout.shared.$libraryFilter) { raw in
                    if let wanted = LibraryFilter(rawValue: raw) { filter = wanted }
                }
                // ⌘F: se la pagina in mezzo non ha una sua ricerca, si cerca nella libreria
                .onReceive(DesktopLayout.shared.$findInPage.dropFirst()) { _ in
                    switch DesktopLayout.shared.path.last {
                    case .playlist, .likedSongs: return
                    default: break
                    }
                    if desktop.isCompact { desktop.libWidth = 300 }
                    isSearching = true
                    isSearchFocused = true
                }
        } else {
            phoneBody
        }
    }

    private var phoneBody: some View {
        ZStack {
            Theme.Color.libraryContent.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    sortRow
                    if isSearching { searchField }

                    if layout == .list {
                        listContent
                    } else {
                        gridContent
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)
            .refreshable {
                guard !connectivity.isOffline else { return }
                await library.refresh()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { headerBlock }
        .toolbar(.hidden, for: .navigationBar)
        .task { await library.refresh() }
        #if DEBUG
        .onAppear { if DebugAutoLogin.opensCreateSheet { isCreatingPlaylist = true } }
        #endif
        .slideUpSheet(isPresented: $isCreatingPlaylist, heightRatio: 0.42) {
            CreateSheet()
        }
        .confirmationDialog("Ordina per", isPresented: $isSortPresented, titleVisibility: .visible) {
            ForEach(LibrarySort.allCases) { option in
                Button(t(option.rawValue)) { sort = option }
            }
        }
    }

    // MARK: Intestazione

    /// Titolo e filtri stanno su un piano rialzato che proietta la propria
    /// ombra sul contenuto: nell'originale lo stacco si vede anche a lista
    /// ferma, non solo scorrendo.
    private var headerBlock: some View {
        VStack(spacing: 0) {
            header
            filterRow
        }
        .background(Theme.Color.base)
        // Senza raggruppare, l'ombra viene disegnata attorno a ogni pezzo con
        // fondo proprio e se ne vedono due sovrapposte.
        .compositingGroup()
        .shadow(color: .black.opacity(0.55), radius: 6, y: 3)
        .zIndex(1)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(Theme.Motion.sheet) { navigator.isSideMenuOpen = true }
            } label: {
                ProfileAvatar(name: session.username, size: 32)
            }
            .buttonStyle(.hand)
            .accessibilityLabel("Profilo e impostazioni")

            Text("La tua libreria")
                .font(Typography.title)
                .foregroundStyle(Theme.Color.textPrimary)

            Spacer(minLength: 0)

            IconButton(
                systemName: "plus",
                size: 22,
                tint: Theme.Color.textPrimary,
                accessibilityText: "Crea una playlist"
            ) {
                isCreatingPlaylist = true
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 6)
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibraryFilter.allCases) { option in
                    FilterChip(title: t(option.localizationKey), isSelected: filter == option) {
                        withAnimation(Theme.Motion.control) {
                            // Ritoccare il filtro attivo torna a "Tutto", come nell'originale.
                            filter = (filter == option && option != .all) ? .all : option
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
        }
        .padding(.bottom, 12)
    }

    private var sortRow: some View {
        HStack {
            Button {
                isSortPresented = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isDescending ? "arrow.down" : "arrow.up")
                        .font(Typography.system(13, .semibold))
                    Text(t(sort.rawValue))
                        .font(Typography.subtitle)
                }
                .foregroundStyle(Theme.Color.textPrimary)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.96))

            Spacer()

            Button {
                withAnimation(Theme.Motion.control) {
                    isSearching.toggle()
                    if !isSearching { query = "" }
                }
                isSearchFocused = isSearching
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(Typography.system(17))
                    .foregroundStyle(isSearching ? Theme.Color.accent : Theme.Color.textPrimary)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.9))
            .accessibilityLabel("Cerca nella tua libreria")
            .padding(.trailing, 14)

            Button {
                withAnimation(Theme.Motion.control) {
                    layout = layout == .list ? .grid : .list
                }
            } label: {
                Image(systemName: layout == .list ? "square.grid.2x2" : "list.bullet")
                    .font(Typography.system(17))
                    .foregroundStyle(Theme.Color.textPrimary)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.9))
            .accessibilityLabel(layout == .list ? "Passa alla griglia" : "Passa alla lista")
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 10)
    }

    private var searchField: some View {
        TextField("", text: $query, prompt: Text("Cerca nella tua libreria").foregroundStyle(Theme.Color.textTertiary))
            .font(Typography.rowTitle)
            .foregroundStyle(Theme.Color.textPrimary)
            .focused($isSearchFocused)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.Color.field))
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.bottom, 10)
    }

    // MARK: Contenuti

    private var listContent: some View {
        LazyVStack(spacing: 0) {
            if showsLiked {
                RouteLink(.likedSongs) {
                    LikedSongsRow(count: library.likedSongs.count)
                }
                .buttonStyle(.hand)
            }

            ForEach(entries) { entry in
                RouteLink(entry.route) {
                    LibraryRow(entry: entry)
                }
                .buttonStyle(.hand)
                .collectionContextMenu(entry, in: navigator)
            }

            if entries.isEmpty && (filter != .all || connectivity.isOffline) {
                EmptyStateView(
                    symbol: emptySymbol,
                    title: emptyTitle,
                    message: emptyMessage
                )
                .padding(.top, 60)
            }
        }
    }

    private var gridContent: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)],
            spacing: 20
        ) {
            if showsLiked {
                RouteLink(.likedSongs) {
                    VStack(alignment: .leading, spacing: 8) {
                        LikedSongsTile(size: gridItemSize)
                        Text("Brani che ti piacciono")
                            .font(Typography.cardTitle)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(2)
                        Text(tCount(library.likedSongs.count, one: "Playlist • 1 brano", many: "Playlist • %lld brani"))
                            .font(Typography.subtitle)
                            .foregroundStyle(Theme.Color.textSecondary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.hand)
            }

            ForEach(entries) { entry in
                RouteLink(entry.route) {
                    VStack(alignment: entry.isCircular ? .center : .leading, spacing: 8) {
                        Group {
                            if let artistId = entry.artistId {
                                ArtistAvatar(artistId: artistId, size: gridItemSize)
                            } else {
                                Artwork(
                                    coverArt: entry.coverArt,
                                    size: gridItemSize,
                                    isCircular: entry.isCircular,
                                    placeholderSymbol: entry.placeholderSymbol
                                )
                            }
                        }
                        Text(t(entry.title))
                            .font(Typography.cardTitle)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(2)
                        Text(t(entry.subtitle))
                            .font(Typography.subtitle)
                            .foregroundStyle(Theme.Color.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: entry.isCircular ? .center : .leading)
                }
                .buttonStyle(.hand)
                .collectionContextMenu(entry, in: navigator)
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
    }

    private var gridItemSize: CGFloat {
        (UIScreen.main.bounds.width - Theme.Metric.screenPadding * 2 - 16) / 2
    }

    // MARK: Composizione dell'elenco

    private var showsLiked: Bool {
        !connectivity.isOffline && (filter == .all || filter == .playlists)
            && (query.isEmpty || t("Brani che ti piacciono").localizedCaseInsensitiveContains(query))
    }

    private func matchesQuery(_ entry: LibraryEntry) -> Bool {
        let text = query.trimmingCharacters(in: .whitespaces)
        return text.isEmpty || entry.title.localizedCaseInsensitiveContains(text) || entry.subtitle.localizedCaseInsensitiveContains(text)
    }

    private var entries: [LibraryEntry] {
        // Senza server si può mostrare soltanto ciò che è già su questo telefono.
        if connectivity.isOffline || filter == .downloaded {
            return downloadedEntries.filter(matchesQuery)
        }

        var result: [LibraryEntry] = []

        if filter == .all || filter == .playlists {
            result += library.playlists.map {
                LibraryEntry(
                    id: "playlist-\($0.id)",
                    target: .playlist($0),
                    title: $0.name,
                    subtitle: tCount($0.songCount ?? 0, one: "Playlist • 1 brano", many: "Playlist • %lld brani"),
                    coverArt: $0.coverArt,
                    isCircular: false,
                    placeholderSymbol: "music.note.list",
                    sortKey: $0.name,
                    route: .playlist(id: $0.id, name: $0.name)
                )
            }
        }
        if filter == .all || filter == .playlists {
            // i mix della Home salvati (Ruscello): pagine playlist rifatte dal server
            result += library.savedMixes.map {
                LibraryEntry(
                    id: "playlist-\($0.id)",
                    title: $0.title,
                    subtitle: t("Playlist • %@", "yG Music"),
                    coverArt: $0.coverArt,
                    isCircular: false,
                    placeholderSymbol: "music.note.list",
                    sortKey: $0.title,
                    route: .mix($0.asMix)
                )
            }
        }
        if filter == .all || filter == .artists {
            // gli artisti appena ascoltati, anche se non li segui: come i recenti di Spotify
            let followed = Set(library.followedArtists.map(\.id))
            result += recents.people.filter { !followed.contains($0.id) }.prefix(5).map {
                LibraryEntry(
                    id: "artist-\($0.id)",
                    title: $0.name,
                    subtitle: t("Artista"),
                    coverArt: nil,
                    artistId: $0.id,
                    isCircular: true,
                    placeholderSymbol: "person.fill",
                    sortKey: $0.name,
                    route: .artist(id: $0.id, name: $0.name)
                )
            }
        }
        if filter == .all || filter == .artists {
            result += library.followedArtists.map {
                LibraryEntry(
                    id: "artist-\($0.id)",
                    target: .artist($0),
                    title: $0.name,
                    subtitle: t("Artista"),
                    coverArt: $0.coverArt,
                    artistId: $0.id,
                    isCircular: true,
                    placeholderSymbol: "person.fill",
                    sortKey: $0.name,
                    route: .artist(id: $0.id, name: $0.name)
                )
            }
        }
        if filter == .all || filter == .albums {
            result += library.savedAlbums.map {
                LibraryEntry(
                    id: "album-\($0.id)",
                    target: .album($0),
                    title: $0.name,
                    subtitle: t("Album • %@", $0.artist ?? ""),
                    coverArt: $0.coverArt,
                    isCircular: false,
                    placeholderSymbol: "music.note",
                    sortKey: $0.name,
                    route: .album(id: $0.id, title: $0.name)
                )
            }
        }

        result = result.filter(matchesQuery)

        let ordered: [LibraryEntry]
        switch sort {
        case .played:
            // gli stessi id delle voci: "playlist-…", "album-…", "artist-…"
            let rank = Dictionary(recents.items.enumerated().map { ("\($1.kind.rawValue)-\($1.id)", $0) }, uniquingKeysWith: min)
            ordered = result.enumerated()
                .sorted { (rank[$0.element.id] ?? .max, $0.offset) < (rank[$1.element.id] ?? .max, $1.offset) }
                .map(\.element)
        case .recent:
            // L'ordine di arrivo dal server è già dal più recente.
            ordered = result
        case .alphabetical:
            ordered = result.sorted { $0.sortKey.localizedCaseInsensitiveCompare($1.sortKey) == .orderedAscending }
        case .creator:
            ordered = result.sorted { $0.subtitle.localizedCaseInsensitiveCompare($1.subtitle) == .orderedAscending }
        }
        // Per la data il verso naturale è dal più recente; per gli altri
        // ordinamenti è dall'inizio dell'alfabeto.
        let wantsReverse = sort == .recent || sort == .played ? !isDescending : isDescending
        let final = wantsReverse ? ordered.reversed() : ordered
        // sul Mac i fissati stanno in cima, nell'ordine in cui sono stati fissati
        guard Platform.isDesktop, !pins.keys.isEmpty else { return final }
        let pinned = pins.keys.compactMap { key in final.first { $0.id == key } }
        return pinned + final.filter { !pins.isPinned($0.id) }
    }

    /// Raccolte presenti su disco, con i dati salvati al momento dello scaricamento.
    private var downloadedEntries: [LibraryEntry] {
        downloads.collections.map { collection in
            LibraryEntry(
                id: "download-\(collection.id)",
                title: collection.title,
                subtitle: t("%@ • Scaricato", t(collection.kind.label)),
                coverArt: collection.coverArt ?? downloads.songs(inCollection: collection.id).first?.coverArt,
                isCircular: false,
                placeholderSymbol: collection.kind == .album ? "music.note" : "music.note.list",
                sortKey: collection.title,
                route: route(for: collection)
            )
        }
    }

    private func route(for collection: DownloadedCollection) -> Route {
        switch collection.kind {
        case .album: return .album(id: collection.id, title: collection.title)
        case .playlist: return .playlist(id: collection.id, name: collection.title)
        case .liked: return .likedSongs
        }
    }

    private var emptySymbol: String {
        if connectivity.isOffline { return "arrow.down.circle" }
        switch filter {
        case .downloaded: return "arrow.down.circle"
        case .playlists: return "music.note.list"
        case .artists: return "person.2"
        case .albums: return "square.stack"
        case .all: return "books.vertical"
        }
    }

    private var emptyTitle: String {
        if connectivity.isOffline { return "Nessun contenuto scaricato" }
        switch filter {
        case .downloaded: return "Nessun contenuto scaricato"
        case .playlists: return "Nessuna playlist"
        case .artists: return "Nessun artista seguito"
        case .albums: return "Nessun album salvato"
        case .all: return "La libreria è vuota"
        }
    }

    private var emptyMessage: String {
        if connectivity.isOffline {
            return "Quando sarai di nuovo in linea, scarica album o playlist per ascoltarli ovunque."
        }
        switch filter {
        case .downloaded: return "Tocca la freccia in una pagina album o playlist per scaricarla."
        case .playlists: return "Tocca il più in alto a destra per crearne una."
        case .artists: return "Segui un artista dalla sua pagina per ritrovarlo qui."
        case .albums: return "Salva un album dalla sua pagina per ritrovarlo qui."
        case .all: return "Aggiungi qualcosa per iniziare."
        }
    }
}

/// Una voce della libreria, indipendentemente dal tipo di contenuto.
struct LibraryEntry: Identifiable {
    let id: String
    /// Elemento di partenza, per il menu che si apre tenendo premuto.
    var target: CollectionTarget?
    let title: String
    let subtitle: String
    let coverArt: String?
    /// Presente per gli artisti: la foto viene risolta dalla cache dedicata.
    var artistId: String? = nil
    let isCircular: Bool
    let placeholderSymbol: String
    let sortKey: String
    let route: Route
}

/// Riga della libreria in modalità lista.
struct LibraryRow: View {

    let entry: LibraryEntry

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let artistId = entry.artistId {
                    ArtistAvatar(artistId: artistId, size: 64)
                } else {
                    Artwork(
                        coverArt: entry.coverArt,
                        size: 64,
                        isCircular: entry.isCircular,
                        placeholderSymbol: entry.placeholderSymbol
                    )
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(t(entry.title))
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                Text(t(entry.subtitle))
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// Voce fissa dei preferiti, con il riquadro sfumato viola e il cuore.
struct LikedSongsRow: View {

    let count: Int

    var body: some View {
        HStack(spacing: 12) {
            LikedSongsTile(size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text("Brani che ti piacciono")
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                HStack(spacing: 5) {
                    Image(systemName: "pin.fill")
                        .font(Typography.system(10))
                        .foregroundStyle(Theme.Color.accent)
                        .rotationEffect(.degrees(45))
                    Text(tCount(count, one: "Playlist • 1 brano", many: "Playlist • %lld brani"))
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// Riquadro sfumato dei brani preferiti.
struct LikedSongsTile: View {

    var size: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.Color.likedTint, Theme.Color.likedTintLight],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            )
            Image(systemName: "heart.fill")
                .font(Typography.system(size * 0.4))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.artworkRadius, style: .continuous))
    }
}

// MARK: - Sul Mac

/// La tendina "Ordina per" della libreria: la spunta su quello scelto.
private struct DesktopSortMenu: View {

    @Binding var sort: LibraryView.LibrarySort
    @Environment(\.sheetDismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Ordina per")
                .font(Typography.system(12, .bold))
                .foregroundStyle(Theme.Color.textSecondary)
                .padding(EdgeInsets(top: 10, leading: 12, bottom: 8, trailing: 12))
            ForEach(LibraryView.LibrarySort.allCases) { option in
                DesktopMenuRow(title: option.rawValue, symbol: option == sort ? "checkmark" : nil) {
                    sort = option
                    dismiss()
                }
            }
        }
        .padding(4)
    }
}

/// La libreria nella colonna a sinistra, come "La tua libreria" di Spotify
/// desktop (webapp `Library.svelte`, `side`): righe più fitte che si evidenziano
/// al passaggio; trascinata stretta (`compact`) restano solo le copertine.
private extension LibraryView {

    var desktopBody: some View {
        VStack(spacing: 0) {
            if desktop.isCompact {
                VStack(spacing: 8) {
                    DesktopBarButton(symbol: "books.vertical", size: 20, help: "Apri La tua libreria") { desktop.libWidth = 300 }
                    DesktopBarButton(symbol: "plus", size: 20, help: "Crea") { isCreatingPlaylist = true }
                }
                .padding(.top, 16)
                .padding(.bottom, 8)
            } else {
                desktopHead
                desktopTools
            }

            ScrollView {
                if layout == .grid, !desktop.isCompact {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 0)], spacing: 0) {
                        if showsLiked { desktopItem(nil) }
                        ForEach(entries) { desktopItem($0) }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                } else {
                    LazyVStack(spacing: 0) {
                        if showsLiked { desktopItem(nil) }
                        ForEach(entries) { desktopItem($0) }
                    }
                    .padding(.horizontal, desktop.isCompact ? 4 : 8)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                }

                if entries.isEmpty, !showsLiked, !desktop.isCompact {
                    VStack(spacing: 6) {
                        Text(t(query.isEmpty ? emptyTitle : "Nessun risultato"))
                            .font(Typography.system(16, .bold))
                            .foregroundStyle(Theme.Color.textPrimary)
                        if query.isEmpty {
                            Text(t(emptyMessage))
                                .font(Typography.system(13))
                                .foregroundStyle(Theme.Color.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 40)
                }
            }
        }
        .background(Theme.Color.base)
        .task { await library.refresh() }
        .slideUpSheet(isPresented: $isCreatingPlaylist, heightRatio: 0.42) { CreateSheet() }
    }

    var desktopHead: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("La tua libreria")
                    .font(Typography.system(16, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                Spacer(minLength: 0)
                DesktopBarButton(symbol: "plus", size: 17, help: "Crea") { isCreatingPlaylist = true }
            }
            .padding(.horizontal, 12)
            .padding(.top, 16)
            .padding(.bottom, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if filter != .all {
                        Button { filter = .all } label: {
                            Image(systemName: "xmark")
                                .font(Typography.system(11, .bold))
                                .foregroundStyle(Theme.Color.textPrimary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Theme.Color.surfaceHighlight))
                        }
                        .buttonStyle(.hand)
                        .help(t("Togli il filtro"))
                    }
                    // come Spotify: scelto un filtro restano solo la X e quello
                    ForEach([LibraryFilter.playlists, .albums, .artists, .downloaded].filter { filter == .all || filter == $0 }) { option in
                        FilterChip(title: t(option.localizationKey), isSelected: filter == option) {
                            filter = filter == option ? .all : option
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
    }

    var desktopTools: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                DesktopBarButton(symbol: "magnifyingglass", size: 14, help: "Cerca nella tua libreria") {
                    isSearching.toggle()
                    if !isSearching { query = "" }
                    isSearchFocused = isSearching
                }
                if isSearching {
                    TextField("", text: $query, prompt: Text("Cerca nella tua libreria").foregroundStyle(Theme.Color.textTertiary))
                        .textFieldStyle(.plain)
                        .font(Typography.system(13))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .focused($isSearchFocused)
                        .autocorrectionDisabled()
                        .onKeyPress(.escape) {
                            query = ""
                            isSearching = false
                            return .handled
                        }
                }
            }
            .padding(.trailing, isSearching ? 8 : 0)
            .frame(maxWidth: isSearching ? 220 : nil)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0x2A2A2A).opacity(isSearching ? 1 : 0)))

            Spacer(minLength: 0)

            Button { isDesktopSortOpen = true } label: {
                HStack(spacing: 6) {
                    Text(t(sort.rawValue)).font(Typography.system(13, .semibold))
                    Image(systemName: "list.bullet").font(Typography.system(12, .semibold))
                }
                .foregroundStyle(Theme.Color.textSecondary)
            }
            .buttonStyle(.hand)
            .fixedSize()
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { desktopSortFrame = $0 }
            .slideUpSheet(
                isPresented: $isDesktopSortOpen,
                desktopAnchor: CGPoint(x: desktopSortFrame.minX, y: desktopSortFrame.maxY + 8), desktopWidth: 220
            ) { DesktopSortMenu(sort: Binding(get: { sort }, set: { sort = $0 })) }

            DesktopBarButton(
                symbol: layout == .list ? "square.grid.2x2" : "list.bullet", size: 14,
                help: layout == .list ? "Vista a griglia" : "Vista a elenco"
            ) { layout = layout == .list ? .grid : .list }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    /// Una voce della colonna; `nil` è "Brani che ti piacciono".
    func desktopItem(_ entry: LibraryEntry?) -> some View {
        let isGrid = layout == .grid && !desktop.isCompact
        let title = entry.map { t($0.title) } ?? t("Brani che ti piacciono")
        let subtitle = entry.map { t($0.subtitle) }
            ?? tCount(library.likedSongs.count, one: "Playlist • 1 brano", many: "Playlist • %lld brani")
        let route = entry?.route ?? .likedSongs
        return DesktopLibraryItem(
            title: title, subtitle: subtitle,
            isNow: route.isSource(of: player.context),
            isGrid: isGrid, isCompact: desktop.isCompact,
            isCircular: entry?.isCircular ?? false,
            isPinned: entry.map { pins.isPinned($0.id) } ?? false,
            isDropTarget: entry != nil && dropTargetId == entry?.id
        ) { side in
            if let entry {
                if let artistId = entry.artistId {
                    ArtistAvatar(artistId: artistId, size: side)
                } else {
                    Artwork(coverArt: entry.coverArt, size: side, cornerRadius: 4, isCircular: entry.isCircular, placeholderSymbol: entry.placeholderSymbol)
                }
            } else {
                LikedSongsTile(size: side)
            }
        } action: {
            desktop.open(route)
        }
        .collectionContextMenu(entry?.target, in: navigator)
        .songDrop(ownPlaylist(entry) != nil) { over in
            if over { dropTargetId = entry?.id } else if dropTargetId == entry?.id { dropTargetId = nil }
        } perform: { ids in
            guard let playlist = ownPlaylist(entry), let client = session.client else { return false }
            Task {
                guard (try? await client.addToPlaylist(playlist.id, songIds: ids)) != nil else {
                    return toast(t("Non è stato possibile salvare"))
                }
                toast(t("Aggiunto a %@", playlist.name))
                await library.refresh()
            }
            return true
        }
    }

    /// La playlist della voce, se è propria: solo quelle accettano brani trascinati.
    private func ownPlaylist(_ entry: LibraryEntry?) -> Playlist? {
        guard case .playlist(let playlist)? = entry?.target, !playlist.id.hasPrefix("dp-"), !playlist.id.hasPrefix("mx-") else { return nil }
        let me = session.me?.username ?? session.username
        return !session.isRuscello || playlist.owner == nil || playlist.owner == me ? playlist : nil
    }
}

extension Route {
    /// Vero se questa pagina è la sorgente di quello che suona: il suo titolo va in verde.
    func isSource(of context: PlaybackContext) -> Bool {
        switch self {
        case .album(let id, _): return context.kind == .album && context.id == id
        case .playlist(let id, _): return context.kind == .playlist && context.id == id
        case .artist(let id, _): return context.kind == .artist && context.id == id
        case .likedSongs: return context.kind == .liked
        case .mix(let mix): return context.id == mix.id
        default: return false
        }
    }
}

/// Riga (o riquadro, in griglia) della libreria nella colonna del Mac.
private struct DesktopLibraryItem<Art: View>: View {

    let title: String
    let subtitle: String
    let isNow: Bool
    let isGrid: Bool
    let isCompact: Bool
    let isCircular: Bool
    var isPinned = false
    var isDropTarget = false
    @ViewBuilder var art: (CGFloat) -> Art
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Group {
                if isGrid {
                    VStack(alignment: .leading, spacing: 8) {
                        // il riquadro si adatta alla colonna: la copertina prende la larghezza che c'è
                        Color.clear.aspectRatio(1, contentMode: .fit).overlay {
                            GeometryReader { proxy in art(proxy.size.width) }
                        }
                        text
                    }
                } else {
                    HStack(spacing: 12) {
                        art(48)
                        if !isCompact {
                            text
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: isCompact ? .center : .leading)
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(isDropTarget ? 0.15 : isHovered ? 0.07 : 0)))
            .overlay {
                if isDropTarget { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.Color.accent, lineWidth: 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
        .onHover { isHovered = $0 }
        .help(isCompact ? title : "")
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(Typography.system(15))
                .foregroundStyle(isNow ? Theme.Color.accent : Theme.Color.textPrimary)
                .lineLimit(1)
            HStack(spacing: 4) {
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(Typography.system(10))
                        .foregroundStyle(Theme.Color.accent)
                        .accessibilityLabel("Fissato")
                }
                Text(subtitle)
                    .font(Typography.system(13))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}
