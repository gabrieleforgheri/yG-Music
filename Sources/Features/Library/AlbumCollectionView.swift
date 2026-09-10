import SwiftUI

/// Elenco verticale di album, aperto dai collegamenti "Mostra tutto".
/// Carica altre pagine man mano che si scorre.
struct AlbumCollectionView: View {

    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss

    let title: String
    /// Tipo accettato da `getAlbumList2`: newest, recent, frequent, byGenre…
    let listType: String
    let genre: String?

    @State private var albums: [Album] = []
    @State private var isLoading = false
    @State private var hasMore = true

    private static let pageSize = 40

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(albums) { album in
                        NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                            ResultRow(
                                coverArt: album.coverArt,
                                title: album.name,
                                subtitle: subtitle(for: album)
                            )
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            // Il caricamento della pagina successiva parte poco prima della fine.
                            if album.id == albums.suffix(6).first?.id {
                                Task { await loadMore() }
                            }
                        }
                    }

                    if isLoading {
                        ProgressView()
                            .tint(Theme.Color.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }

                    if albums.isEmpty && !isLoading {
                        EmptyStateView(symbol: "square.stack", title: "Nessun album da mostrare")
                            .padding(.top, 80)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .navigationTitle(t(title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task { await loadMore() }
    }

    private func subtitle(for album: Album) -> String {
        var parts: [String] = []
        if let artist = album.artist, !artist.isEmpty { parts.append(artist) }
        if let year = album.year, year > 0 { parts.append("\(year)") }
        return parts.joined(separator: " • ")
    }

    private func loadMore() async {
        guard let client = session.client, hasMore, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let page = (try? await client.albumList(
            type: listType,
            size: Self.pageSize,
            offset: albums.count,
            genre: genre
        )) ?? []

        // Il server smette di restituire risultati: non serve chiedere altre pagine.
        if page.count < Self.pageSize { hasMore = false }

        // Alcuni tipi di elenco possono ripetere elementi fra pagine successive.
        let known = Set(albums.map(\.id))
        albums.append(contentsOf: page.filter { !known.contains($0.id) })
    }
}

/// Elenco alfabetico di tutti gli artisti della libreria, con indice a lettere.
struct AllArtistsView: View {

    @EnvironmentObject private var session: AppSession

    @State private var artists: [Artist] = []
    @State private var searchText = ""
    @State private var isLoading = true

    private var filtered: [Artist] {
        guard !searchText.isEmpty else { return artists }
        return artists.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filtered) { artist in
                        NavigationLink(value: Route.artist(id: artist.id, name: artist.name)) {
                            ResultRow(
                                coverArt: artist.coverArt,
                                title: artist.name,
                                subtitle: albumCountText(artist),
                                artistId: artist.id,
                                isCircular: true,
                                placeholderSymbol: "person.fill"
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if isLoading {
                        ProgressView()
                            .tint(Theme.Color.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .searchable(text: $searchText, prompt: "Cerca fra gli artisti")
        .navigationTitle(t("Artisti"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task {
            guard artists.isEmpty else { return }
            guard let client = session.client else { isLoading = false; return }
            artists = (try? await client.allArtists()) ?? []
            isLoading = false
        }
    }

    private func albumCountText(_ artist: Artist) -> String {
        let count = artist.albumCount ?? 0
        return tCount(count, one: "1 album", many: "%lld album")
    }
}

/// Tutti gli album della libreria, in ordine alfabetico.
struct AllAlbumsView: View {
    var body: some View {
        AlbumCollectionView(title: t("Album"), listType: "alphabeticalByName", genre: nil)
    }
}

/// Tutte le playlist salvate sul server.
struct AllPlaylistsView: View {

    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(library.playlists) { playlist in
                        NavigationLink(value: Route.playlist(id: playlist.id, name: playlist.name)) {
                            ResultRow(
                                coverArt: playlist.coverArt,
                                title: playlist.name,
                                subtitle: tCount(playlist.songCount ?? 0, one: "1 brano", many: "%lld brani"),
                                placeholderSymbol: "music.note.list"
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if library.playlists.isEmpty {
                        EmptyStateView(
                            symbol: "music.note.list",
                            title: "Nessuna playlist",
                            message: "Creane una dalla libreria."
                        )
                        .padding(.top, 80)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, MainTabView.bottomContentInset)
            }
            .refreshable { await library.refresh() }
        }
        .navigationTitle(t("Playlist"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}
