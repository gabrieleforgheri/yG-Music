import SwiftUI
import Combine

/// Stato condiviso della libreria: preferiti, playlist, album e artisti salvati.
/// Tiene una copia locale per rispondere subito ai tap e riallinea il server in background.
@MainActor
final class LibraryStore: ObservableObject {

    @Published private(set) var likedSongs: [Song] = []
    @Published private(set) var savedAlbums: [Album] = []
    @Published private(set) var followedArtists: [Artist] = []
    @Published private(set) var playlists: [Playlist] = []
    /// Mix di yG Music salvati nella libreria (solo con Ruscello).
    @Published private(set) var savedMixes: [RuscelloMix] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    /// Identificativi preferiti, per interrogazioni immediate durante il disegno delle liste.
    @Published private(set) var likedSongIds: Set<String> = []
    private var savedAlbumIds: Set<String> = []
    private var followedArtistIds: Set<String> = []

    private(set) var storedClient: SubsonicClient?
    /// L'API di yG Music: va impostata prima di `client`, che fa partire il caricamento.
    var ruscello: RuscelloClient?

    var client: SubsonicClient? {
        get { storedClient }
        set {
            storedClient = newValue
            guard newValue != nil else { return }
            Task {
                // Prima si mostra l'ultima copia salvata, poi si chiede al
                // server: così la libreria non appare vuota per un istante.
                await restoreFromCache()
                await refresh()
            }
        }
    }

    /// Vero finché non è arrivata la prima risposta del server: serve a
    /// distinguere "ancora niente" da "davvero vuoto".
    @Published private(set) var hasLoadedOnce = false

    // MARK: Interrogazioni

    func isLiked(_ song: Song) -> Bool { likedSongIds.contains(song.id) }
    func isSaved(_ album: Album) -> Bool { savedAlbumIds.contains(album.id) }
    func isFollowed(_ artist: Artist) -> Bool { followedArtistIds.contains(artist.id) }
    func isSaved(mix id: String) -> Bool { savedMixes.contains { $0.id == id } }

    // MARK: Caricamento

    func refresh() async {
        guard let client else { return }
        isLoading = true
        defer { isLoading = false }

        async let starredTask = try? client.starred()
        async let playlistsTask = try? client.playlists()
        async let mixesTask = try? ruscello?.mixes()

        if let starred = await starredTask {
            likedSongs = starred.songs
            savedAlbums = starred.albums
            followedArtists = starred.artists
            likedSongIds = Set(starred.songs.map(\.id))
            savedAlbumIds = Set(starred.albums.map(\.id))
            followedArtistIds = Set(starred.artists.map(\.id))
            hasLoadedOnce = true

            await LibraryCache.shared.save(starred.songs, in: .likedSongs)
            await LibraryCache.shared.save(starred.albums, in: .savedAlbums)
            await LibraryCache.shared.save(starred.artists, in: .followedArtists)
        }
        if let mixes = await mixesTask {
            savedMixes = mixes.saved + mixes.savedMore
            await LibraryCache.shared.save(savedMixes, in: .savedMixes)
        }
        // Una risposta mancata non svuota quello che è già a schermo.
        if let items = await playlistsTask {
            playlists = items
            hasLoadedOnce = true
            await LibraryCache.shared.save(items, in: .playlists)
        }
    }

    /// Ricarica l'ultima copia salvata, senza toccare la rete.
    private func restoreFromCache() async {
        if let songs = await LibraryCache.shared.load([Song].self, from: .likedSongs) {
            likedSongs = songs
            likedSongIds = Set(songs.map(\.id))
        }
        if let albums = await LibraryCache.shared.load([Album].self, from: .savedAlbums) {
            savedAlbums = albums
            savedAlbumIds = Set(albums.map(\.id))
        }
        if let artists = await LibraryCache.shared.load([Artist].self, from: .followedArtists) {
            followedArtists = artists
            followedArtistIds = Set(artists.map(\.id))
        }
        if let items = await LibraryCache.shared.load([Playlist].self, from: .playlists) {
            playlists = items
        }
        if ruscello != nil, let mixes = await LibraryCache.shared.load([RuscelloMix].self, from: .savedMixes) {
            savedMixes = mixes
        }
    }

    // MARK: Modifiche

    /// Salva o toglie un mix dalla libreria, subito; se il server rifiuta si torna indietro.
    func toggleSave(mix: RuscelloMix) {
        guard let ruscello else { return }
        let saving = !isSaved(mix: mix.id)
        let before = savedMixes
        savedMixes = saving ? [mix] + savedMixes : savedMixes.filter { $0.id != mix.id }
        Task {
            do {
                try await ruscello.send(saving ? "POST" : "DELETE", "mix/\(mix.id)/salva")
                toast(saving ? t("Aggiunto alla tua libreria") : t("Rimosso dalla tua libreria"))
            } catch {
                savedMixes = before
                toast(t("Non è stato possibile salvare"))
            }
        }
    }

    /// Il cuore cambia subito stato; se il server rifiuta si torna indietro.
    func toggleLike(song: Song) {
        let wasLiked = likedSongIds.contains(song.id)
        applyLike(!wasLiked, to: song)

        Task {
            do {
                if wasLiked {
                    try await client?.unstar(songId: song.id)
                } else {
                    try await client?.star(songId: song.id)
                }
            } catch {
                applyLike(wasLiked, to: song)
                Haptics.warning()
                errorMessage = "Non è stato possibile aggiornare i preferiti."
            }
        }
    }

    private func applyLike(_ liked: Bool, to song: Song) {
        if liked {
            likedSongIds.insert(song.id)
            if !likedSongs.contains(where: { $0.id == song.id }) {
                likedSongs.insert(song, at: 0)
            }
        } else {
            likedSongIds.remove(song.id)
            likedSongs.removeAll { $0.id == song.id }
        }
    }

    /// Una playlist di Deezer (`dp-`) si salva come un album: poi compare fra le playlist.
    func isSaved(playlistId: String) -> Bool { playlists.contains { $0.id == playlistId } }

    func toggleSave(playlistId: String) async {
        do {
            if isSaved(playlistId: playlistId) {
                try await client?.unstar(albumId: playlistId)
            } else {
                try await client?.star(albumId: playlistId)
            }
        } catch {
            toast(t("Non è stato possibile salvare"))
        }
        await refresh()
    }

    func toggleSave(album: Album) {
        let wasSaved = savedAlbumIds.contains(album.id)
        if wasSaved {
            savedAlbumIds.remove(album.id)
            savedAlbums.removeAll { $0.id == album.id }
        } else {
            savedAlbumIds.insert(album.id)
            savedAlbums.insert(album, at: 0)
        }

        Task {
            do {
                if wasSaved {
                    try await client?.unstar(albumId: album.id)
                } else {
                    try await client?.star(albumId: album.id)
                }
            } catch {
                await refresh()
            }
        }
    }

    func toggleFollow(artist: Artist) {
        let wasFollowed = followedArtistIds.contains(artist.id)
        if wasFollowed {
            followedArtistIds.remove(artist.id)
            followedArtists.removeAll { $0.id == artist.id }
        } else {
            followedArtistIds.insert(artist.id)
            followedArtists.insert(artist, at: 0)
        }

        Task {
            do {
                if wasFollowed {
                    try await client?.unstar(artistId: artist.id)
                } else {
                    try await client?.star(artistId: artist.id)
                }
            } catch {
                await refresh()
            }
        }
    }

    // MARK: Playlist

    @discardableResult
    func createPlaylist(named name: String, songIds: [String] = []) async -> Playlist? {
        do {
            let created = try await client?.createPlaylist(name: name, songIds: songIds)
            await refresh()
            return created
        } catch {
            errorMessage = "Non è stato possibile creare la playlist."
            return nil
        }
    }

    func addSongs(_ songIds: [String], toPlaylist playlistId: String) async {
        do {
            try await client?.addToPlaylist(playlistId, songIds: songIds)
            await refresh()
        } catch {
            errorMessage = "Non è stato possibile aggiornare la playlist."
        }
    }

    func deletePlaylist(_ playlistId: String) async {
        do {
            try await client?.deletePlaylist(playlistId)
            playlists.removeAll { $0.id == playlistId }
        } catch {
            errorMessage = "Non è stato possibile eliminare la playlist."
        }
    }

    func renamePlaylist(_ playlistId: String, to name: String) async {
        do {
            try await client?.renamePlaylist(playlistId, to: name)
            await refresh()
        } catch {
            errorMessage = "Non è stato possibile rinominare la playlist."
        }
    }
}
