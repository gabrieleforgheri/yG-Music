import SwiftUI

/// Carica e tiene il contenuto della Home.
/// Le richieste partono in parallelo: la pagina si compone man mano che arrivano.
/// Uno scaffale per genere, nella forma in cui viene conservato su disco.
struct GenreShelf: Codable {
    let genre: String
    let albums: [Album]
}

@MainActor
final class HomeViewModel: ObservableObject {

    @Published private(set) var quickPicks: [Album] = []
    @Published private(set) var mixes: [Mix] = []
    @Published private(set) var recentlyPlayed: [Album] = []
    @Published private(set) var mostPlayed: [Album] = []
    @Published private(set) var recentlyAdded: [Album] = []
    @Published private(set) var favouriteArtists: [Artist] = []
    /// Scaffali per genere: titolo della sezione e album che lo compongono.
    @Published private(set) var genreShelves: [(genre: String, albums: [Album])] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private var hasLoaded = false

    /// Tinte usate per le fasce delle card mix, nell'ordine in cui compaiono.
    private static let mixTints: [UInt32] = [
        0x8C67AB, 0x1E3264, 0xE8115B, 0x148A08, 0xB95D06, 0x0D73EC, 0xE13300, 0x503750
    ]

    func loadIfNeeded(client: SubsonicClient?) async {
        guard !hasLoaded else { return }
        // La copia salvata compare subito, poi si aggiorna dal server.
        await restoreFromCache()
        await load(client: client)
    }

    /// Ricarica l'ultima Home buona, così un singhiozzo del server non la svuota.
    private func restoreFromCache() async {
        if let albums = await LibraryCache.shared.load([Album].self, from: .homeRecent) {
            recentlyPlayed = albums
            if quickPicks.isEmpty { quickPicks = Array(albums.prefix(8)) }
        }
        if let albums = await LibraryCache.shared.load([Album].self, from: .homeFrequent) {
            mostPlayed = albums
        }
        if let albums = await LibraryCache.shared.load([Album].self, from: .homeNewest) {
            recentlyAdded = albums
        }
        if let stored = await LibraryCache.shared.load([Mix].self, from: .homeMixes) {
            mixes = stored
        }
        if let shelves = await LibraryCache.shared.load([GenreShelf].self, from: .homeGenreShelves) {
            genreShelves = shelves.map { (genre: $0.genre, albums: $0.albums) }
        }
    }

    func load(client: SubsonicClient?) async {
        guard let client else { return }
        isLoading = true
        errorMessage = nil

        async let recent = try? client.albumList(type: "recent", size: 12)
        async let frequent = try? client.albumList(type: "frequent", size: 12)
        async let newest = try? client.albumList(type: "newest", size: 12)
        async let starredData = try? client.starred()
        async let genreList = try? client.genres()

        let recentAlbums = await recent ?? []
        let frequentAlbums = await frequent ?? []
        let newestAlbums = await newest ?? []
        let starred = await starredData
        let genres = await genreList ?? []

        // Una risposta vuota non cancella quello che si sta guardando: può
        // essere un singhiozzo del server, non una libreria svuotata.
        if !recentAlbums.isEmpty { recentlyPlayed = recentAlbums }
        if !frequentAlbums.isEmpty { mostPlayed = frequentAlbums }
        if !newestAlbums.isEmpty { recentlyAdded = newestAlbums }
        if let artists = starred?.artists, !artists.isEmpty { favouriteArtists = artists }

        await LibraryCache.shared.save(recentAlbums, in: .homeRecent)
        await LibraryCache.shared.save(frequentAlbums, in: .homeFrequent)
        await LibraryCache.shared.save(newestAlbums, in: .homeNewest)

        // La griglia in cima riprende gli ultimi ascolti; se il server non ne ha,
        // si ripiega sugli album salvati e poi sulle novità.
        let quickSource = !recentlyPlayed.isEmpty
            ? recentlyPlayed
            : (starred?.albums.isEmpty == false ? starred!.albums : recentlyAdded)
        if !quickSource.isEmpty { quickPicks = Array(quickSource.prefix(8)) }

        // I generi più corposi diventano mix e scaffali dedicati.
        let topGenres = genres
            .filter { ($0.songCount ?? 0) > 30 }
            .sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
            .prefix(10)

        // Gli album di ciascun genere servono sia alle copertine dei mix sia agli scaffali:
        // si chiedono una volta sola, in parallelo.
        let albumsByGenre = await fetchAlbumsByGenre(client: client, genres: Array(topGenres))

        let builtMixes = buildMixes(
            genres: Array(topGenres),
            starred: starred,
            albumsByGenre: albumsByGenre,
            fallback: recentlyPlayed
        )
        if !builtMixes.isEmpty {
            mixes = builtMixes
            await LibraryCache.shared.save(builtMixes, in: .homeMixes)
        }

        let shelves: [GenreShelf] = topGenres.prefix(4).compactMap { genre in
            guard let albums = albumsByGenre[genre.value], !albums.isEmpty else { return nil }
            return GenreShelf(genre: genre.value, albums: albums)
        }
        if !shelves.isEmpty {
            genreShelves = shelves.map { (genre: $0.genre, albums: $0.albums) }
            await LibraryCache.shared.save(shelves, in: .homeGenreShelves)
        }

        isLoading = false
        hasLoaded = true

        // Le copertine di tutto ciò che è a schermo si anticipano nelle misure
        // grandi, così aprire un album non mostra mai il segnaposto.
        let visible = (quickPicks + recentlyPlayed + mostPlayed + recentlyAdded).map(\.coverArt)
        ArtworkStore.shared.preload(visible, client: client)
    }

    /// Scarica in parallelo gli album dei generi indicati.
    private func fetchAlbumsByGenre(client: SubsonicClient, genres: [Genre]) async -> [String: [Album]] {
        await withTaskGroup(of: (String, [Album]).self) { group in
            for genre in genres {
                group.addTask {
                    let albums = (try? await client.albumList(type: "byGenre", size: 12, genre: genre.value)) ?? []
                    return (genre.value, albums)
                }
            }
            var result: [String: [Album]] = [:]
            for await (name, albums) in group where !albums.isEmpty {
                result[name] = albums
            }
            return result
        }
    }

    /// Costruisce i mix mostrati sotto "Fatti per te".
    private func buildMixes(
        genres: [Genre],
        starred: StarredPayload?,
        albumsByGenre: [String: [Album]],
        fallback: [Album]
    ) -> [Mix] {
        var result: [Mix] = []

        // Un mix per ciascuno dei generi più presenti in libreria; la copertina
        // è quella di un album di quel genere, non un album qualsiasi.
        for (index, genre) in genres.prefix(6).enumerated() {
            let genreCover = albumsByGenre[genre.value]?.first?.coverArt
            let fallbackCover = fallback.indices.contains(index) ? fallback[index].coverArt : fallback.first?.coverArt
            let cover = genreCover ?? fallbackCover
            result.append(
                Mix(
                    id: "genre-\(genre.value)",
                    title: t("Mix %@", genre.value),
                    subtitle: mixSubtitle(for: genre.value),
                    source: .genre(genre.value),
                    coverArt: cover,
                    tintHex: Self.mixTints[index % Self.mixTints.count]
                )
            )
        }

        // Un mix per gli artisti seguiti.
        for (offset, artist) in (starred?.artists ?? []).prefix(3).enumerated() {
            result.append(
                Mix(
                    id: "artist-\(artist.id)",
                    title: t("Radio di %@", artist.name),
                    subtitle: t("%@ e artisti simili", artist.name),
                    source: .artist(id: artist.id, name: artist.name),
                    coverArt: artist.coverArt,
                    tintHex: Self.mixTints[(offset + 6) % Self.mixTints.count]
                )
            )
        }

        // Una pescata libera, sempre in fondo.
        result.append(
            Mix(
                id: "discovery",
                title: t("Scoperta settimanale"),
                subtitle: t("Brani pescati da tutta la tua libreria"),
                source: .discovery,
                coverArt: fallback.last?.coverArt,
                tintHex: 0x1E3264
            )
        )
        return result
    }

    /// Riga sotto il titolo della card mix: i primi artisti del genere, quando si conoscono.
    private func mixSubtitle(for genre: String) -> String {
        t("Il meglio di %@ dalla tua libreria", genre)
    }
}
