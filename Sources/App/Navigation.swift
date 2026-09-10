import SwiftUI

/// Destinazioni raggiungibili da qualunque stack di navigazione.
enum Route: Hashable {
    case album(id: String, title: String)
    case artist(id: String, name: String)
    case playlist(id: String, name: String)
    case genre(name: String)
    case likedSongs
    case allArtists
    case allAlbums
    case madeForYou(seedId: String, title: String, subtitle: String)
    case settings
}

extension View {
    /// Registra una volta sola le destinazioni per ogni `NavigationStack`.
    func withAppDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .album(let id, let title):
                AlbumView(albumId: id, placeholderTitle: title)
            case .artist(let id, let name):
                ArtistView(artistId: id, placeholderName: name)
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
            case .madeForYou(let seedId, let title, let subtitle):
                MixView(seedSongId: seedId, title: title, subtitle: subtitle)
            case .settings:
                SettingsView()
            }
        }
    }
}
