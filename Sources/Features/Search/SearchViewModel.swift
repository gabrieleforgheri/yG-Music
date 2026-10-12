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

    /// Ultimi contenuti aperti dalla ricerca, mostrati quando il campo è vuoto.
    @Published private(set) var recentItems: [RecentSearchItem] = []

    var client: SubsonicClient?
    /// Solo con Ruscello: da qui i mix fatti per l'utente, che Cerca trova per nome.
    var ruscello: RuscelloClient?
    private var madeMixes = Mixes()
    /// I mix trovati dall'ultima ricerca, per id: stanno in `playlists` come righe, la pagina è quella del mix.
    @Published private(set) var foundMixes: [String: RuscelloMix] = [:]
    private var topMix: RuscelloMix?
    /// Attesa dopo l'ultimo tasto: su Ruscello è un'impostazione del server (`searchTypingMs`).
    var typingDelayMs = 280

    private var searchTask: Task<Void, Never>?
    private var allPlaylists: [Playlist] = []
    private static let recentKey = "recentSearchItems"

    init() {
        recentItems = Self.storedRecents()
    }

    /// Le ricerche recenti salvate: le legge anche la tendina sotto il campo del Mac.
    static func storedRecents() -> [RecentSearchItem] {
        guard let data = UserDefaults.standard.data(forKey: recentKey) else { return [] }
        return (try? JSONDecoder().decode([RecentSearchItem].self, from: data)) ?? []
    }

    var hasResults: Bool {
        !artists.isEmpty || !albums.isEmpty || !songs.isEmpty || !playlists.isEmpty
    }

    /// Il risultato migliore, mostrato nel riquadro grande in cima.
    var topResult: SearchTopResult? {
        let normalized = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !normalized.isEmpty else { return nil }

        // Un mix chiamato per nome ("top 50 italia") batte brani e artisti (`Mixes.find`).
        if let topMix { return .mix(topMix) }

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
        async let mixList = try? ruscello?.mixes()

        genres = (await genreList ?? [])
            .filter { ($0.songCount ?? 0) > 0 }
            .sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
        allPlaylists = await playlistList ?? []
        if let mixes = await mixList { madeMixes = mixes }
    }

    // MARK: Ricerca

    /// Piccolo ritardo dopo l'ultimo tasto premuto, per non interrogare il server a ogni carattere.
    private func scheduleSearch() {
        searchTask?.cancel()
        let text = query.trimmingCharacters(in: .whitespaces)

        guard !text.isEmpty else {
            artists = []; albums = []; songs = []; playlists = []
            foundMixes = [:]; topMix = nil
            hasSearched = false
            isSearching = false
            return
        }

        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(typingDelayMs))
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
            songs = result.songs
            // Come Spotify, le playlist stanno a parte dagli album: prima le proprie (search3 non
            // le copre, si filtrano qui), poi i mix fatti per l'utente, poi quelle di Deezer, che
            // Ruscello dà in `playlist` e, per gli altri client Subsonic, anche fra gli album con id `dp-`.
            albums = result.albums.filter { !$0.id.hasPrefix("dp-") }
            let mine = allPlaylists.filter { !$0.id.hasPrefix("dp-") && $0.name.localizedCaseInsensitiveContains(text) }
            var seen = Set<String>()
            let deezer = (result.deezerPlaylists + result.albums.filter { $0.id.hasPrefix("dp-") })
                .filter { seen.insert($0.id).inserted }
                .map {
                    Playlist(id: $0.id, name: $0.name, comment: nil, owner: "Deezer", songCount: $0.songCount,
                             duration: $0.duration, created: nil, changed: nil, coverArt: $0.coverArt, public: nil, entry: nil)
                }
            let made = madeMixes.find(text)
            foundMixes = Dictionary(uniqueKeysWithValues: made.list.map { ($0.id, $0) })
            topMix = made.top
            let mixes = made.list.map {
                Playlist(id: $0.id, name: $0.title, comment: nil, owner: "yG Music", songCount: nil,
                         duration: nil, created: nil, changed: nil, coverArt: $0.coverArt, public: nil, entry: nil)
            }
            playlists = mine + mixes + deezer
            hasSearched = true
        } catch {
            guard !Task.isCancelled else { return }
            artists = []; albums = []; songs = []; playlists = []
            foundMixes = [:]; topMix = nil
            hasSearched = true
        }
    }

    // MARK: Cronologia

    /// Registra un contenuto aperto dalla ricerca, in cima e senza doppioni.
    func remember(_ item: RecentSearchItem) {
        var updated = recentItems.filter { !($0.id == item.id && $0.kind == item.kind) }
        updated.insert(item, at: 0)
        recentItems = Array(updated.prefix(20))
        persistRecents()
    }

    func removeRecent(_ item: RecentSearchItem) {
        recentItems.removeAll { $0.id == item.id && $0.kind == item.kind }
        persistRecents()
    }

    func clearRecents() {
        recentItems = []
        UserDefaults.standard.removeObject(forKey: Self.recentKey)
    }

    private func persistRecents() {
        guard let data = try? JSONEncoder().encode(recentItems) else { return }
        UserDefaults.standard.set(data, forKey: Self.recentKey)
    }
}

/// Cosa finisce nel riquadro "Risultato principale".
enum SearchTopResult {
    case artist(Artist)
    case album(Album)
    case song(Song)
    /// Un mix di yG Music chiamato per nome.
    case mix(RuscelloMix)
}
