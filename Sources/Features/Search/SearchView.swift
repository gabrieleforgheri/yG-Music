import SwiftUI

/// Cerca: campo di ricerca, generi da sfogliare quando il campo è vuoto,
/// risultati con filtri per tipo quando si digita.
struct SearchView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore

    @StateObject private var model = SearchViewModel()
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
        ZStack(alignment: .top) {
            Theme.Color.base.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                if model.query.isEmpty {
                    browseContent
                } else {
                    resultsContent
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            model.client = session.client
            await model.loadBrowse()
        }
        .sheet(item: $songMenuTarget) { song in
            SongActionSheet(song: song)
        }
    }

    // MARK: Intestazione

    private var header: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                NavigationLink(value: Route.settings) {
                    ProfileAvatar(name: session.username, size: 32)
                }
                .accessibilityLabel("Profilo e impostazioni")

                Text("Cerca")
                    .font(Typography.title)
                    .foregroundStyle(Theme.Color.textPrimary)

                Spacer(minLength: 0)
            }

            searchField

            if !model.query.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SearchScope.allCases) { option in
                            FilterChip(title: option.rawValue, isSelected: scope == option) {
                                withAnimation(Theme.Motion.control) { scope = option }
                            }
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .animation(Theme.Motion.control, value: model.query.isEmpty)
    }

    /// Campo bianco pieno con lente a sinistra: è l'elemento più riconoscibile della pagina.
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.black)

            TextField(
                "",
                text: $model.query,
                prompt: Text("Cosa vuoi ascoltare?")
                    .foregroundStyle(Color.black.opacity(0.6))
            )
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.black)
            .tint(.black)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .focused($isFieldFocused)
            .onSubmit { model.rememberSearch(model.query) }

            if !model.query.isEmpty {
                Button {
                    model.query = ""
                    isFieldFocused = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.black)
                }
                .accessibilityLabel("Cancella la ricerca")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white))
    }

    // MARK: Sfoglia

    private var browseContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !model.recentSearches.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Ricerche recenti")
                                .font(Typography.sectionHeader)
                                .foregroundStyle(Theme.Color.textPrimary)
                            Spacer()
                            Button("Cancella") { model.clearRecentSearches() }
                                .font(Typography.caption)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)

                        ForEach(model.recentSearches, id: \.self) { term in
                            Button {
                                model.query = term
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 18))
                                        .foregroundStyle(Theme.Color.textSecondary)
                                        .frame(width: 32)
                                    Text(term)
                                        .font(Typography.rowTitle)
                                        .foregroundStyle(Theme.Color.textPrimary)
                                    Spacer()
                                    Button {
                                        model.removeRecentSearch(term)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 13))
                                            .foregroundStyle(Theme.Color.textSecondary)
                                            .frame(width: 32, height: 40)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Rimuovi \(term) dalle ricerche recenti")
                                }
                                .padding(.horizontal, Theme.Metric.screenPadding)
                                .frame(height: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text("Sfoglia tutto")
                        .font(Typography.sectionHeader)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .padding(.horizontal, Theme.Metric.screenPadding)

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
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
                }
            }
            .padding(.top, 8)
            .padding(.bottom, MainTabView.bottomContentInset)
        }
        .scrollDismissesKeyboard(.immediately)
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

                        TopResultCard(result: top)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.bottom, 24)
                    }

                    if scope == .all || scope == .songs {
                        resultSection("Brani", isVisible: !model.songs.isEmpty) {
                            ForEach(Array(model.songs.prefix(scope == .all ? 4 : model.songs.count).enumerated()), id: \.element.id) { index, song in
                                SongRow(
                                    song: song,
                                    isCurrent: player.currentSong?.id == song.id,
                                    onTap: { playSongs(from: index) },
                                    onMenu: { songMenuTarget = song }
                                )
                                .padding(.horizontal, Theme.Metric.screenPadding)
                            }
                        }
                    }

                    if scope == .all || scope == .artists {
                        resultSection("Artisti", isVisible: !model.artists.isEmpty) {
                            ForEach(model.artists.prefix(scope == .all ? 4 : model.artists.count)) { artist in
                                NavigationLink(value: Route.artist(id: artist.id, name: artist.name)) {
                                    ResultRow(
                                        coverArt: artist.coverArt,
                                        title: artist.name,
                                        subtitle: "Artista",
                                        artistId: artist.id,
                                        isCircular: true,
                                        placeholderSymbol: "person.fill"
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if scope == .all || scope == .albums {
                        resultSection("Album", isVisible: !model.albums.isEmpty) {
                            ForEach(model.albums.prefix(scope == .all ? 4 : model.albums.count)) { album in
                                NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                                    ResultRow(
                                        coverArt: album.coverArt,
                                        title: album.name,
                                        subtitle: "Album • \(album.artist ?? "")"
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if scope == .all || scope == .playlists {
                        resultSection("Playlist", isVisible: !model.playlists.isEmpty) {
                            ForEach(model.playlists.prefix(scope == .all ? 4 : model.playlists.count)) { playlist in
                                NavigationLink(value: Route.playlist(id: playlist.id, name: playlist.name)) {
                                    ResultRow(
                                        coverArt: playlist.coverArt,
                                        title: playlist.name,
                                        subtitle: "Playlist • \(playlist.songCount ?? 0) brani",
                                        placeholderSymbol: "music.note.list"
                                    )
                                }
                                .buttonStyle(.plain)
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
                    Text(title)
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

    private func playSongs(from index: Int) {
        model.rememberSearch(model.query)
        player.play(
            songs: model.songs,
            startAt: index,
            context: PlaybackContext(kind: .search, title: "Risultati per \"\(model.query)\"", id: nil)
        )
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
                .font(.system(size: 15, weight: .bold))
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

    let result: SearchTopResult

    var body: some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 12) {
                Group {
                    if case .artist(let artist) = result {
                        ArtistAvatar(artistId: artist.id, size: 92)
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
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(subtitle)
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
        }
    }

    private var title: String {
        switch result {
        case .artist(let artist): return artist.name
        case .album(let album): return album.name
        case .song(let song): return song.title
        }
    }

    private var subtitle: String {
        switch result {
        case .artist: return "Artista"
        case .album(let album): return "Album • \(album.artist ?? "")"
        case .song(let song): return "Brano • \(song.artist ?? "")"
        }
    }

    private var route: Route {
        switch result {
        case .artist(let artist): return .artist(id: artist.id, name: artist.name)
        case .album(let album): return .album(id: album.id, title: album.name)
        case .song(let song): return .album(id: song.albumId ?? "", title: song.album ?? song.title)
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
                Text(title)
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 6)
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
                .font(.system(size: 34))
                .foregroundStyle(Theme.Color.textTertiary)
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.Color.textPrimary)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
    }
}
