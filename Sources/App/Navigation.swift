import SwiftUI

/// Destinazioni raggiungibili da qualunque stack di navigazione.
enum Route: Hashable {
    case album(id: String, title: String)
    /// Un album aperto da un link a un suo brano.
    case albumSong(id: String, title: String, song: String)
    case artist(id: String, name: String)
    /// Discografia completa di un artista, con i filtri Album / Singoli / Compilation.
    case artistDiscography(id: String, name: String)
    case playlist(id: String, name: String)
    case genre(name: String)
    case likedSongs
    case allArtists
    case allAlbums
    case allPlaylists
    /// Elenco verticale di album con un titolo, usato dai "Mostra tutto" della Home.
    case albumCollection(title: String, type: String, genre: String?)
    case mix(Mix)
    /// Tutte le classifiche Top 50, dal "Mostra tutto" della Home di Ruscello.
    case charts([RuscelloMix])
    case settings
    case listeningStats
    case recentlyPlayed
    case whatsNew
    case hiddenSongs
    case downloads
    /// La pagina Cerca: sul Mac è una pagina come le altre, aperta dal campo in alto.
    case search
}

extension View {
    /// Registra una volta sola le destinazioni per ogni `NavigationStack`.
    func withAppDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .album(let id, let title):
                AlbumView(albumId: id, placeholderTitle: title)
            case .albumSong(let id, let title, let song):
                AlbumView(albumId: id, placeholderTitle: title, linkedSongId: song)
            case .artist(let id, let name):
                ArtistView(artistId: id, placeholderName: name)
            case .artistDiscography(let id, let name):
                ArtistDiscographyView(artistId: id, artistName: name)
            case .playlist(let id, let name):
                PlaylistView(playlistId: id, placeholderName: name)
            case .genre(let name):
                GenreView(genre: name)
            case .likedSongs:
                LikedSongsView()
            case .allArtists:
                AllArtistsView()
            case .allAlbums:
                AllAlbumsView()
            case .allPlaylists:
                AllPlaylistsView()
            case .albumCollection(let title, let type, let genre):
                AlbumCollectionView(title: title, listType: type, genre: genre)
            case .mix(let mix):
                MixView(mix: mix)
            case .charts(let charts):
                ChartsView(charts: charts)
            case .settings:
                SettingsView()
            case .listeningStats:
                ListeningStatsView()
            case .recentlyPlayed:
                RecentlyPlayedView()
            case .whatsNew:
                WhatsNewView()
            case .hiddenSongs:
                HiddenSongsView()
            case .downloads:
                DownloadsView()
            case .search:
                SearchView()
            }
        }
    }
}

/// Una voce che apre una pagina. Sul telefono è un `NavigationLink`; sul Mac
/// passa dall'impalcatura, perché la libreria sta in una colonna fuori dallo stack.
struct RouteLink<Label: View>: View {

    let route: Route
    @ViewBuilder var label: () -> Label

    init(_ route: Route, @ViewBuilder label: @escaping () -> Label) {
        self.route = route
        self.label = label
    }

    var body: some View {
        if Platform.isDesktop {
            Button { DesktopLayout.shared.open(route) } label: { label() }
        } else {
            NavigationLink(value: route) { label() }
        }
    }
}
