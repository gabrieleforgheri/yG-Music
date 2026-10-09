import Foundation
import CryptoKit
import UIKit

// MARK: - Credenziali

struct Credentials: Codable, Equatable {
    var baseURL: URL
    var username: String
    var password: String
    /// Tipo del server dichiarato da `ping` (OpenSubsonic), ricordato per
    /// sapere anche senza rete se le funzioni di yG Music ci sono.
    var serverType: String? = nil

    var isRuscello: Bool { serverType == "ruscello" }

    /// Normalizza quello che l'utente digita: aggiunge lo schema se manca,
    /// rimuove spazi e slash finali, accetta anche un `/rest` già incollato.
    static func normalize(server input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        if text.lowercased().hasSuffix("/rest") { text.removeLast(5) }
        return URL(string: text)
    }
}

// MARK: - Errori

enum SubsonicError: LocalizedError, Equatable {
    case invalidServer
    case network(String)
    case server(code: Int, message: String)
    case decoding(String)
    case unexpectedPayload

    var errorDescription: String? {
        switch self {
        case .invalidServer:
            return "Indirizzo del server non valido."
        case .network(let detail):
            return detail
        case .server(let code, let message):
            // 40 = credenziali errate, 70 = risorsa non trovata
            if code == 40 { return "Nome utente o password non corretti." }
            return message
        case .decoding(let detail):
            return "Risposta del server non leggibile. \(detail)"
        case .unexpectedPayload:
            return "Il server ha risposto in un formato inatteso."
        }
    }

    /// Vero quando l'errore richiede di rimandare l'utente al login.
    var requiresReauthentication: Bool {
        if case .server(let code, _) = self { return code == 40 || code == 41 || code == 50 }
        return false
    }
}

// MARK: - Client

/// Client per l'API Subsonic esposta da Navidrome.
/// Autenticazione con token salato (mai la password in chiaro nella query).
final class SubsonicClient: @unchecked Sendable {

    private let credentials: Credentials
    private let session: URLSession
    /// Salt fisso per gli indirizzi di copertine e brani.
    private let stableSalt = SubsonicClient.randomSalt()

    /// Nome client inviato a ogni richiesta; compare nei log di Navidrome.
    private static let clientName = "yG Music iOS"
    private static let apiVersion = "1.16.1"

    init(credentials: Credentials, session: URLSession? = nil) {
        self.credentials = credentials
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 20
            // Senza rete le richieste devono fallire subito: aspettare che la
            // connettività torni lascerebbe l'app appesa in modalità aereo.
            config.waitsForConnectivity = false
            config.timeoutIntervalForResource = 60
            config.requestCachePolicy = .returnCacheDataElseLoad
            config.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 256 << 20)
            self.session = URLSession(configuration: config)
        }
    }

    var server: Credentials { credentials }

    // MARK: Costruzione URL

    /// Parametri di autenticazione, con salt nuovo a ogni chiamata.
    private func authParameters() -> [URLQueryItem] {
        parameters(salt: Self.randomSalt())
    }

    /// Parametri con un salt fisso per tutta la sessione.
    ///
    /// Copertine e brani vanno chiesti sempre con lo stesso indirizzo: con un
    /// salt nuovo ogni volta l'URL cambia a ogni disegno, la cache non
    /// riconosce più l'immagine e la copertina sparisce per poi ricomparire
    /// quando finisce di riscaricarsi.
    private func mediaParameters() -> [URLQueryItem] {
        parameters(salt: stableSalt)
    }

    private func parameters(salt: String) -> [URLQueryItem] {
        let token = Insecure.MD5
            .hash(data: Data((credentials.password + salt).utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return [
            URLQueryItem(name: "u", value: credentials.username),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: Self.apiVersion),
            URLQueryItem(name: "c", value: Self.clientName),
            URLQueryItem(name: "f", value: "json")
        ]
    }

    /// Credenziali Subsonic con un salt nuovo, per l'API di yG Music su Ruscello.
    func freshAuthQuery() -> [URLQueryItem] { authParameters() }

    private static func randomSalt() -> String {
        (0..<16).map { _ in String("0123456789abcdef".randomElement()!) }.joined()
    }

    /// URL completo per un endpoint, autenticato. Usato anche per stream e copertine.
    /// `stableAuth` tiene fermo l'indirizzo fra una richiesta e l'altra.
    func url(for endpoint: String, parameters: [String: String] = [:], stableAuth: Bool = false) -> URL? {
        var components = URLComponents(
            url: credentials.baseURL.appendingPathComponent("rest/\(endpoint).view"),
            resolvingAgainstBaseURL: false
        )
        var items = stableAuth ? mediaParameters() : authParameters()
        items.append(contentsOf: parameters.map { URLQueryItem(name: $0.key, value: $0.value) })
        components?.queryItems = items
        return components?.url
    }

    // MARK: Esecuzione

    private func request<P: Decodable>(
        _ endpoint: String,
        parameters: [String: String] = [:],
        as type: P.Type = P.self
    ) async throws -> P {
        guard let url = url(for: endpoint, parameters: parameters) else {
            throw SubsonicError.invalidServer
        }

        let data: Data
        do {
            let (payload, response) = try await session.data(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw SubsonicError.network("Il server ha risposto con codice \(http.statusCode).")
            }
            data = payload
        } catch let error as SubsonicError {
            throw error
        } catch {
            // Una richiesta annullata (la pagina che l'aveva chiesta è stata
            // chiusa) non è un problema di rete: segnalarla come tale metteva
            // l'app "non in linea" tornando in fretta alla Home da un album.
            if Self.isCancellation(error) { throw CancellationError() }
            throw SubsonicError.network(Self.friendlyMessage(for: error))
        }

        // Prima si controlla lo stato applicativo: Subsonic risponde 200 anche sugli errori.
        if let status = try? JSONDecoder().decode(SubsonicEnvelope<SubsonicStatus>.self, from: data).response,
           status.isFailure {
            throw SubsonicError.server(
                code: status.error?.code ?? -1,
                message: status.error?.message ?? "Errore del server."
            )
        }

        do {
            return try JSONDecoder().decode(SubsonicEnvelope<P>.self, from: data).response
        } catch {
            throw SubsonicError.decoding(error.localizedDescription)
        }
    }

    static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static func friendlyMessage(for error: Error) -> String {
        let nsError = error as NSError
        switch nsError.code {
        case NSURLErrorNotConnectedToInternet:
            return "Nessuna connessione a internet."
        case NSURLErrorTimedOut:
            return "Il server non ha risposto in tempo."
        case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost:
            return "Impossibile raggiungere il server."
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted:
            return "Connessione sicura non riuscita. Controlla il certificato del server."
        default:
            return nsError.localizedDescription
        }
    }

    // MARK: - Endpoint

    /// Verifica le credenziali e restituisce il tipo di server, se lo dichiara.
    @discardableResult
    func ping() async throws -> String? {
        try await request("ping", as: SubsonicStatus.self).type
    }

    // Artisti

    func allArtists() async throws -> [Artist] {
        try await request("getArtists", as: ArtistsPayload.self).flattened
    }

    func artist(id: String) async throws -> Artist {
        guard let artist = try await request("getArtist", parameters: ["id": id], as: ArtistPayload.self).artist
        else { throw SubsonicError.unexpectedPayload }
        return artist
    }

    func artistInfo(id: String) async throws -> ArtistInfo? {
        try await request("getArtistInfo2", parameters: ["id": id, "count": "12"], as: ArtistInfoPayload.self).artistInfo2
    }

    /// `id` fa trovare l'artista giusto a Ruscello anche con un omonimo più famoso.
    func topSongs(artist name: String, id: String? = nil, limit: Int = 10) async throws -> [Song] {
        var parameters = ["artist": name, "count": "\(limit)"]
        if let id { parameters["id"] = id }
        return try await request("getTopSongs", parameters: parameters, as: TopSongsPayload.self).songs
    }

    // Album

    func album(id: String) async throws -> Album {
        guard let album = try await request("getAlbum", parameters: ["id": id], as: AlbumPayload.self).album
        else { throw SubsonicError.unexpectedPayload }
        return album
    }

    /// `type`: newest, recent, frequent, random, starred, alphabeticalByName, byGenre, byYear.
    func albumList(
        type: String,
        size: Int = 20,
        offset: Int = 0,
        genre: String? = nil
    ) async throws -> [Album] {
        var parameters = ["type": type, "size": "\(size)", "offset": "\(offset)"]
        if let genre { parameters["genre"] = genre }
        return try await request("getAlbumList2", parameters: parameters, as: AlbumListPayload.self).albums
    }

    // Brani

    /// `gain`: Ruscello aggiunge il ReplayGain, che nelle liste può mancare.
    func song(id: String, gain: Bool = false) async throws -> Song {
        let parameters = gain ? ["id": id, "gain": "1"] : ["id": id]
        guard let song = try await request("getSong", parameters: parameters, as: SongPayload.self).song
        else { throw SubsonicError.unexpectedPayload }
        return song
    }

    func songsByGenre(_ genre: String, count: Int) async throws -> [Song] {
        try await request("getSongsByGenre", parameters: ["genre": genre, "count": "\(count)"], as: SongsByGenrePayload.self).songsByGenre?.song ?? []
    }

    func randomSongs(limit: Int = 50, genre: String? = nil) async throws -> [Song] {
        var parameters = ["size": "\(limit)"]
        if let genre { parameters["genre"] = genre }
        return try await request("getRandomSongs", parameters: parameters, as: RandomSongsPayload.self).songs
    }

    /// Brani simili: alla base della coda "Radio" e dei mix generati.
    func similarSongs(to id: String, limit: Int = 50) async throws -> [Song] {
        try await request("getSimilarSongs2", parameters: ["id": id, "count": "\(limit)"], as: SimilarSongsPayload.self).songs
    }

    // Ricerca

    func search(
        _ query: String,
        artistCount: Int = 10,
        albumCount: Int = 20,
        songCount: Int = 30,
        songOffset: Int = 0
    ) async throws -> SearchPayload {
        try await request("search3", parameters: [
            "query": query,
            "artistCount": "\(artistCount)",
            "albumCount": "\(albumCount)",
            "songCount": "\(songCount)",
            "songOffset": "\(songOffset)"
        ], as: SearchPayload.self)
    }

    // Playlist

    func playlists() async throws -> [Playlist] {
        try await request("getPlaylists", as: PlaylistsPayload.self).items
    }

    func playlist(id: String) async throws -> Playlist {
        guard let playlist = try await request("getPlaylist", parameters: ["id": id], as: PlaylistPayload.self).playlist
        else { throw SubsonicError.unexpectedPayload }
        return playlist
    }

    @discardableResult
    func createPlaylist(name: String, songIds: [String] = []) async throws -> Playlist? {
        let parameters = ["name": name]
        // `songId` va ripetuto una volta per brano, quindi serve il costruttore dedicato.
        if songIds.isEmpty {
            return try await request("createPlaylist", parameters: parameters, as: PlaylistPayload.self).playlist
        }
        return try await requestRepeating(
            "createPlaylist",
            parameters: parameters,
            repeated: ("songId", songIds),
            as: PlaylistPayload.self
        ).playlist
    }

    func addToPlaylist(_ playlistId: String, songIds: [String]) async throws {
        _ = try await requestRepeating(
            "updatePlaylist",
            parameters: ["playlistId": playlistId],
            repeated: ("songIdToAdd", songIds),
            as: EmptyPayload.self
        )
    }

    func removeFromPlaylist(_ playlistId: String, indices: [Int]) async throws {
        _ = try await requestRepeating(
            "updatePlaylist",
            parameters: ["playlistId": playlistId],
            repeated: ("songIndexToRemove", indices.map(String.init)),
            as: EmptyPayload.self
        )
    }

    /// Riordina i brani di una playlist.
    ///
    /// Subsonic non ha un comando di riordino: `updatePlaylist` sa solo togliere
    /// per posizione e aggiungere in fondo. Si sfrutta il fatto che il server
    /// applica prima le rimozioni e poi le aggiunte, quindi togliendo tutto e
    /// riaggiungendo nell'ordine voluto la playlist finisce come si desidera.
    func reorderPlaylist(_ playlistId: String, songIds: [String], previousCount: Int) async throws {
        guard previousCount > 0 else {
            try await addToPlaylist(playlistId, songIds: songIds)
            return
        }
        _ = try await requestRepeating(
            "updatePlaylist",
            parameters: ["playlistId": playlistId],
            repeatedGroups: [
                ("songIndexToRemove", (0..<previousCount).map(String.init)),
                ("songIdToAdd", songIds)
            ],
            as: EmptyPayload.self
        )
    }

    func renamePlaylist(
        _ playlistId: String,
        to name: String,
        comment: String? = nil,
        isPublic: Bool? = nil
    ) async throws {
        var parameters = ["playlistId": playlistId, "name": name]
        if let comment { parameters["comment"] = comment }
        if let isPublic { parameters["public"] = isPublic ? "true" : "false" }
        _ = try await request("updatePlaylist", parameters: parameters, as: EmptyPayload.self)
    }

    func deletePlaylist(_ playlistId: String) async throws {
        _ = try await request("deletePlaylist", parameters: ["id": playlistId], as: EmptyPayload.self)
    }

    // Preferiti

    func starred() async throws -> StarredPayload {
        try await request("getStarred2", as: StarredPayload.self)
    }

    func star(songId: String? = nil, albumId: String? = nil, artistId: String? = nil) async throws {
        try await setStar(true, songId: songId, albumId: albumId, artistId: artistId)
    }

    func unstar(songId: String? = nil, albumId: String? = nil, artistId: String? = nil) async throws {
        try await setStar(false, songId: songId, albumId: albumId, artistId: artistId)
    }

    private func setStar(_ starred: Bool, songId: String?, albumId: String?, artistId: String?) async throws {
        var parameters: [String: String] = [:]
        if let songId { parameters["id"] = songId }
        if let albumId { parameters["albumId"] = albumId }
        if let artistId { parameters["artistId"] = artistId }
        guard !parameters.isEmpty else { return }
        _ = try await request(starred ? "star" : "unstar", parameters: parameters, as: EmptyPayload.self)
    }

    // Generi

    func genres() async throws -> [Genre] {
        try await request("getGenres", as: GenresPayload.self).items
    }

    // Testi

    /// Testi del brano: prima quelli sincronizzati (estensione OpenSubsonic),
    /// poi il testo piatto dell'endpoint classico come ripiego. Con un server
    /// che non dichiara l'estensione i testi restano disponibili, solo senza
    /// lo scorrimento a tempo.
    func lyrics(songId: String, artist: String?, title: String) async throws -> LyricsPayload.Lyric? {
        if let synced = try? await request(
            "getLyricsBySongId", parameters: ["id": songId], as: LyricsPayload.self
        ).best, !(synced.line ?? []).isEmpty {
            return synced
        }

        var parameters = ["title": title]
        if let artist, !artist.isEmpty { parameters["artist"] = artist }
        guard let plain = try? await request("getLyrics", parameters: parameters, as: PlainLyricsPayload.self).lyrics,
              let text = plain.value, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }

        let lines = text
            .components(separatedBy: .newlines)
            .map { LyricsPayload.Line(start: nil, value: $0.trimmingCharacters(in: .whitespaces)) }
        return LyricsPayload.Lyric(lang: nil, synced: false, line: lines)
    }

    // Riproduzione

    /// Registra l'ascolto sul server (aggiorna conteggi e "ascoltati di recente").
    func scrobble(songId: String, submission: Bool, isPrivate: Bool = false) async throws {
        var parameters = ["id": songId, "submission": submission ? "true" : "false"]
        if isPrivate { parameters["privata"] = "1" }
        _ = try await request("scrobble", parameters: parameters, as: EmptyPayload.self)
    }

    /// OpenSubsonic: a che punto è il brano e se suona (`playing`, `paused`, `stopped`).
    /// Ruscello conta gli ascolti da qui, uguale per ogni client.
    func reportPlayback(songId: String, positionMs: Int, state: String, isPrivate: Bool = false) async throws {
        var parameters = ["mediaId": songId, "mediaType": "song", "positionMs": "\(positionMs)", "state": state]
        if isPrivate { parameters["privata"] = "1" }
        _ = try await request("reportPlayback", parameters: parameters, as: EmptyPayload.self)
    }

    // MARK: URL di media

    /// URL di streaming per un brano, con la qualità richiesta.
    func streamURL(for songId: String, quality: AudioQuality) -> URL? {
        var parameters = ["id": songId]
        if let bitRate = quality.maxBitRate {
            parameters["maxBitRate"] = "\(bitRate)"
            parameters["format"] = "mp3"
        } else {
            parameters["format"] = "raw"
        }
        return url(for: "stream", parameters: parameters, stableAuth: true)
    }

    /// URL della copertina alla dimensione richiesta in punti.
    ///
    /// La misura viene portata al gradino superiore fra pochi valori fissi:
    /// le copertine delle intestazioni si rimpiccioliscono mentre si scorre, e
    /// con la misura esatta l'indirizzo cambiava a ogni pixel, facendo
    /// ripartire il caricamento senza che arrivasse mai a termine.
    func coverArtURL(_ coverArt: String?, size: CGFloat) -> URL? {
        guard let coverArt, !coverArt.isEmpty else { return nil }
        let pixels = Self.artworkStep(forPoints: size)
        return url(for: "getCoverArt", parameters: ["id": coverArt, "size": "\(pixels)"], stableAuth: true)
    }

    /// Gradini di misura richiesti al server, in pixel.
    private static func artworkStep(forPoints points: CGFloat) -> Int {
        let wanted = points * UIScreen.main.scale
        let steps: [CGFloat] = [96, 160, 256, 400, 640, 900, 1200]
        return Int(steps.first { $0 >= wanted } ?? steps.last!)
    }

    // MARK: Richieste con parametri ripetuti

    /// Alcuni endpoint accettano lo stesso nome di parametro più volte (es. `songId`).
    private func requestRepeating<P: Decodable>(
        _ endpoint: String,
        parameters: [String: String],
        repeated: (name: String, values: [String]),
        as type: P.Type
    ) async throws -> P {
        try await requestRepeating(
            endpoint,
            parameters: parameters,
            repeatedGroups: [repeated],
            as: type
        )
    }

    /// Variante con più parametri ripetuti, nell'ordine in cui vanno inviati.
    private func requestRepeating<P: Decodable>(
        _ endpoint: String,
        parameters: [String: String],
        repeatedGroups: [(name: String, values: [String])],
        as type: P.Type
    ) async throws -> P {
        var components = URLComponents(
            url: credentials.baseURL.appendingPathComponent("rest/\(endpoint).view"),
            resolvingAgainstBaseURL: false
        )
        var items = authParameters()
        items.append(contentsOf: parameters.map { URLQueryItem(name: $0.key, value: $0.value) })
        for group in repeatedGroups {
            items.append(contentsOf: group.values.map { URLQueryItem(name: group.name, value: $0) })
        }
        components?.queryItems = items

        guard let url = components?.url, let queryItems = components?.queryItems else {
            throw SubsonicError.invalidServer
        }

        // Riordinare una playlist lunga produrrebbe un URL enorme: oltre una certa
        // soglia i parametri viaggiano nel corpo della richiesta, sfruttando
        // l'estensione `formPost` dichiarata dal server.
        let repeatedCount = repeatedGroups.reduce(0) { $0 + $1.values.count }
        let request: URLRequest = {
            guard repeatedCount > 40 else { return URLRequest(url: url) }

            var endpointComponents = URLComponents(
                url: credentials.baseURL.appendingPathComponent("rest/\(endpoint).view"),
                resolvingAgainstBaseURL: false
            )
            endpointComponents?.queryItems = nil
            var post = URLRequest(url: endpointComponents?.url ?? url)
            post.httpMethod = "POST"
            post.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

            var body = URLComponents()
            body.queryItems = queryItems
            post.httpBody = body.percentEncodedQuery?.data(using: .utf8)
            return post
        }()

        let data: Data
        do {
            let (payload, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw SubsonicError.network("Il server ha risposto con codice \(http.statusCode).")
            }
            data = payload
        } catch let error as SubsonicError {
            throw error
        } catch {
            // Una richiesta annullata (la pagina che l'aveva chiesta è stata
            // chiusa) non è un problema di rete: segnalarla come tale metteva
            // l'app "non in linea" tornando in fretta alla Home da un album.
            if Self.isCancellation(error) { throw CancellationError() }
            throw SubsonicError.network(Self.friendlyMessage(for: error))
        }

        if let status = try? JSONDecoder().decode(SubsonicEnvelope<SubsonicStatus>.self, from: data).response,
           status.isFailure {
            throw SubsonicError.server(
                code: status.error?.code ?? -1,
                message: status.error?.message ?? "Errore del server."
            )
        }
        do {
            return try JSONDecoder().decode(SubsonicEnvelope<P>.self, from: data).response
        } catch {
            throw SubsonicError.decoding(error.localizedDescription)
        }
    }
}