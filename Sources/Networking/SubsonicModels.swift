import Foundation

// MARK: - Involucro di risposta

/// Ogni risposta Subsonic è annidata sotto la chiave `subsonic-response`.
struct SubsonicEnvelope<Payload: Decodable>: Decodable {
    let response: Payload

    private enum CodingKeys: String, CodingKey {
        case response = "subsonic-response"
    }
}

/// Campi comuni a ogni risposta, usati per intercettare gli errori applicativi.
struct SubsonicStatus: Decodable {
    let status: String
    let version: String?
    let error: SubsonicErrorBody?
    /// OpenSubsonic: nome del server (`ruscello`, `navidrome`, …).
    let type: String?

    var isFailure: Bool { status == "failed" }
}

struct SubsonicErrorBody: Decodable {
    let code: Int
    let message: String?
}

// MARK: - Entità

struct Song: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let album: String?
    let albumId: String?
    let artist: String?
    let artistId: String?
    let coverArt: String?
    let duration: Int?
    let track: Int?
    let discNumber: Int?
    let year: Int?
    let genre: String?
    let suffix: String?
    let contentType: String?
    let bitRate: Int?
    let size: Int?
    let starred: String?
    let userRating: Int?
    let playCount: Int?
    let bpm: Int?
    /// OpenSubsonic: `explicit`, `clean` o assente.
    var explicitStatus: String? = nil
    var replayGain: ReplayGain? = nil

    var isStarred: Bool { starred != nil }
    var isExplicit: Bool { explicitStatus == "explicit" }
    /// Durata formattata `m:ss`, come nelle liste tracce.
    var durationText: String { Self.formatDuration(duration) }

    static func formatDuration(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "0:00" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct ReplayGain: Codable, Hashable {
    let trackGain: Double?
}

/// Data OpenSubsonic, con le parti che il server conosce.
struct ItemDate: Codable, Hashable {
    let year: Int?
    let month: Int?
    let day: Int?

    var date: Date? {
        guard let year, let month, let day else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day))
    }
}

struct RecordLabel: Codable, Hashable {
    let name: String
}

struct Album: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let artist: String?
    let artistId: String?
    let coverArt: String?
    let songCount: Int?
    let duration: Int?
    let year: Int?
    let genre: String?
    let created: String?
    let starred: String?
    let playCount: Int?
    /// OpenSubsonic, da Ruscello: data d'uscita, etichette e tipo (`album`, `single`, `ep`, `compilation`).
    var releaseDate: ItemDate? = nil
    var recordLabels: [RecordLabel]? = nil
    var releaseTypes: [String]? = nil
    /// Presente solo nella risposta di `getAlbum`.
    let song: [Song]?

    var isStarred: Bool { starred != nil }
    var tracks: [Song] { song ?? [] }

    enum ReleaseGroup { case album, single, compilation }

    /// Album, singolo/EP o compilation, come `releaseGroup` della webapp.
    var releaseGroup: ReleaseGroup {
        switch releaseTypes?.first {
        case "compilation": return .compilation
        case "single", "ep": return .single
        case "album": return .album
        default: return (songCount ?? 0) <= 3 ? .single : .album
        }
    }
}

struct Artist: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let coverArt: String?
    let albumCount: Int?
    let artistImageUrl: String?
    let starred: String?
    /// Presente solo nella risposta di `getArtist`.
    let album: [Album]?

    var isStarred: Bool { starred != nil }
    var albums: [Album] { album ?? [] }

    /// Indirizzo dell'immagine dell'artista fornito dal server.
    /// Va preferito a `getCoverArt`, che per gli artisti può non avere la cache.
    var imageURL: URL? {
        guard let artistImageUrl, !artistImageUrl.isEmpty else { return nil }
        return URL(string: artistImageUrl)
    }
}

struct ArtistInfo: Decodable, Hashable {
    let biography: String?
    let smallImageUrl: String?
    let mediumImageUrl: String?
    let largeImageUrl: String?
    let similarArtist: [Artist]?

    var similar: [Artist] { similarArtist ?? [] }
}

struct Playlist: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let comment: String?
    let owner: String?
    let songCount: Int?
    let duration: Int?
    let created: String?
    let changed: String?
    let coverArt: String?
    /// Visibile agli altri utenti del server.
    let `public`: Bool?
    let entry: [Song]?
    /// Ruscello: chiave di condivisione delle proprie playlist private.
    var chiave: String? = nil

    var tracks: [Song] { entry ?? [] }
    var isPublic: Bool { self.public ?? false }
}

struct Genre: Decodable, Hashable, Identifiable {
    let value: String
    let songCount: Int?
    let albumCount: Int?

    var id: String { value }
}

// MARK: - Payload dei singoli endpoint

struct ArtistsPayload: Decodable {
    struct Index: Decodable { let name: String; let artist: [Artist]? }
    struct Container: Decodable { let index: [Index]? }
    let artists: Container?

    var flattened: [Artist] { (artists?.index ?? []).flatMap { $0.artist ?? [] } }
}

struct ArtistPayload: Decodable { let artist: Artist? }
struct ArtistInfoPayload: Decodable { let artistInfo2: ArtistInfo? }
struct AlbumPayload: Decodable { let album: Album? }
struct SongPayload: Decodable { let song: Song? }

struct AlbumListPayload: Decodable {
    struct Container: Decodable { let album: [Album]? }
    let albumList2: Container?

    var albums: [Album] { albumList2?.album ?? [] }
}

struct PlaylistsPayload: Decodable {
    struct Container: Decodable { let playlist: [Playlist]? }
    let playlists: Container?

    var items: [Playlist] { playlists?.playlist ?? [] }
}

struct PlaylistPayload: Decodable { let playlist: Playlist? }

struct SearchPayload: Decodable {
    struct Result: Decodable {
        let artist: [Artist]?
        let album: [Album]?
        let song: [Song]?
        /// Ruscello: le playlist di Deezer, con la forma di un album.
        var playlist: [Album]? = nil
    }
    let searchResult3: Result?

    var artists: [Artist] { searchResult3?.artist ?? [] }
    var albums: [Album] { searchResult3?.album ?? [] }
    var songs: [Song] { searchResult3?.song ?? [] }
    var deezerPlaylists: [Album] { searchResult3?.playlist ?? [] }
}

struct SongsByGenrePayload: Decodable {
    struct Container: Decodable { let song: [Song]? }
    let songsByGenre: Container?
}

struct GenresPayload: Decodable {
    struct Container: Decodable { let genre: [Genre]? }
    let genres: Container?

    var items: [Genre] { genres?.genre ?? [] }
}

struct StarredPayload: Decodable {
    struct Container: Decodable {
        let artist: [Artist]?
        let album: [Album]?
        let song: [Song]?
    }
    let starred2: Container?

    var artists: [Artist] { starred2?.artist ?? [] }
    var albums: [Album] { starred2?.album ?? [] }
    var songs: [Song] { starred2?.song ?? [] }
}

struct SimilarSongsPayload: Decodable {
    struct Container: Decodable { let song: [Song]? }
    let similarSongs2: Container?

    var songs: [Song] { similarSongs2?.song ?? [] }
}

struct TopSongsPayload: Decodable {
    struct Container: Decodable { let song: [Song]? }
    let topSongs: Container?

    var songs: [Song] { topSongs?.song ?? [] }
}

struct RandomSongsPayload: Decodable {
    struct Container: Decodable { let song: [Song]? }
    let randomSongs: Container?

    var songs: [Song] { randomSongs?.song ?? [] }
}

struct LyricsPayload: Decodable {
    struct Line: Decodable {
        let start: Int?
        let value: String
        init(start: Int?, value: String) { self.start = start; self.value = value }
    }
    struct Lyric: Decodable {
        let lang: String?
        let synced: Bool?
        let line: [Line]?
        init(lang: String?, synced: Bool?, line: [Line]?) { self.lang = lang; self.synced = synced; self.line = line }
    }
    struct Container: Decodable { let structuredLyrics: [Lyric]? }
    let lyricsList: Container?

    var best: Lyric? {
        let all = lyricsList?.structuredLyrics ?? []
        return all.first(where: { $0.synced == true }) ?? all.first
    }
}

/// La regola del testo a tempo, una sola per anteprima e pagina intera (webapp `lib/lyrics.ts`).
extension LyricsPayload.Lyric {
    /// Ha i tempi riga per riga: il ripiego piatto no, e non si accende niente.
    var isSynced: Bool { synced == true && (line ?? []).contains { $0.start != nil } }

    /// La riga che si sta cantando: l'ultima il cui inizio è passato. Nil senza tempi o
    /// prima della prima riga.
    func activeIndex(at seconds: Double) -> Int? {
        guard isSynced else { return nil }
        let milliseconds = Int(seconds * 1000)
        return (line ?? []).lastIndex { ($0.start ?? 0) <= milliseconds }
    }

    /// Le righe dell'anteprima: da quella in corso, o dalla prima se il testo non ha tempi.
    func preview(at seconds: Double) -> [String] {
        (line ?? []).dropFirst(activeIndex(at: seconds) ?? 0).prefix(4).map { $0.value.isEmpty ? "♪" : $0.value }
    }
}

/// Testo piatto dell'endpoint Subsonic classico, senza tempi.
struct PlainLyricsPayload: Decodable {
    struct Lyrics: Decodable {
        let artist: String?
        let title: String?
        let value: String?
    }
    let lyrics: Lyrics?
}

/// Risposta senza corpo (star, scrobble, updatePlaylist...).
struct EmptyPayload: Decodable {}
