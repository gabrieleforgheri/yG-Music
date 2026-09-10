import SwiftUI

/// Gestisce ricerca a digitazione, cronologia e l'elenco dei generi da sfogliare.
@MainActor
final class SearchViewModel: ObservableObject {

    @Published var query: String = "" { didSet { scheduleSearch() } }
    @Published private(set) var artists: [Artist] = []
    @Published private(set) var albums: [Album] = []
    @Published private(set) var songs: [Song] = []
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var genres: [Genre] = []
    @Published private(set) var isSearching = false
    @Published private(set) var hasSearched = false

    /// Ultime ricerche, mostrate quando il campo è vuoto.
    @Published private(set) var recentSearches: [String] = []

    var client: SubsonicClient?

    private var searchTask: Task<Void, Never>?
    private var allPlaylists: [Playlist] = []
    private static let recentKey = "recentSearches"

    init() {
        recentSearches = UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? []
    }

    var hasResults: Bool {
        !artists.isEmpty || !albums.isEmpty || !songs.isEmpty || !playlists.isEmpty
    }

    /// Il risultato migliore mostrato nel riquadro grande in cima, come su Spotify.
    var topResult: SearchTopResult? {
        let normalized = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !normalized.isEmpty else { return nil }

        // Un titolo che coincide esattamente batte tutto il resto.
        if let artist = artists.first(where: { $0.name.lowercased() == normalized }) {
            return .artist(artist)
        }
        if let album = albums.first(where: { $0.name.lowercased() == normalized }) {
            return .album(album)
        }
        if let song = songs.first(where: { $0.title.lowercased() == normalized }) {
            return .song(song)
        }
        if let artist = artists.first { return .artist(artist) }
        if let album = albums.first { return .album(album) }
        if let song = songs.first { return .song(song) }
        return nil
    }

    // MARK: Caricamento iniziale

    func loadBrowse() async {
        guard genres.isEmpty, let client else { return }
        async let genreList = try? client.genres()
        async let playlistList = try? client.playlists()

        genres = (await genreList ?? [])
            .filter { ($0.songCount ?? 0) > 0 }
            .sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
        allPlaylists = await playlistList ?? []
    }

    // MARK: Ricerca

    /// Piccolo ritardo dopo l'ultimo tasto premuto, per non interrogare il server a ogni carattere.
    private func scheduleSearch() {
        searchTask?.cancel()
        let text = query.trimmingCharacters(in: .whitespaces)

        guard !text.isEmpty else {
            artists = []; albums = []; songs = []; playlists = []
            hasSearched = false
            isSearching = false
            return
        }

        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            await performSearch(text)
        }
    }

    private func performSearch(_ text: String) async {
        guard let client else { return }
        isSearching = true
        defer { isSearching = false }

        do {
            let result = try await client.search(text)
            guard !Task.isCancelled else { return }
            artists = result.artists
            albums = result.albums
            songs = result.songs
            // Le playlist non sono coperte da search3: si filtrano in locale.
            playlists = allPlaylists.filter { $0.name.localizedCaseInsensitiveContains(text) }
            hasSearched = true
        } catch {
            guard !Task.isCancelled else { return }
            artists = []; albums = []; songs = []; playlists = []
            hasSearched = true
        }
    }

    // MARK: Cronologia

    func rememberSearch(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        var updated = recentSearches.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        updated.insert(trimmed, at: 0)
        recentSearches = Array(updated.prefix(12))
        UserDefaults.standard.set(recentSearches, forKey: Self.recentKey)
    }

    func removeRecentSearch(_ text: String) {
        recentSearches.removeAll { $0 == text }
        UserDefaults.standard.set(recentSearches, forKey: Self.recentKey)
    }

    func clearRecentSearches() {
        recentSearches = []
        UserDefaults.standard.removeObject(forKey: Self.recentKey)
    }
}

/// Cosa finisce nel riquadro "Risultato principale".
enum SearchTopResult {
    case artist(Artist)
    case album(Album)
    case song(Song)
}
