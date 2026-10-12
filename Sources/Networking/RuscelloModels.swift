import Foundation

// Le risposte dell'API di yG Music (`/app/api/*`) che l'app usa.

/// Un mix fatto dal server (Daily Mix, per artista, per genere, radio,
/// Scoperta settimanale, Radar delle novità, On Repeat, Repeat Rewind,
/// classifiche Top 50). Id `mx-…`.
struct RuscelloMix: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case daily, artist, genre, radio, discover, radar, `repeat`, rewind, chart
        /// Un tipo nato dopo questa versione: non fa più fallire la lettura di
        /// tutto `/mix` (la 2.0.2 sì), la tessera si scarta (`Mixes`).
        case other

        init(from decoder: Decoder) throws {
            self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }
    }
    let id: String
    let kind: Kind
    /// Per una classifica il codice del paese (`it`, `us`, … o `global`).
    let name: String
    let artists: [String]
    /// Vuota per una classifica che il server non ha ancora costruito.
    let coverArt: String?
    /// Le classifiche da mostrare nella Home; le altre stanno dietro "Mostra tutto".
    var featured: Bool? = nil

    /// Il titolo nella lingua del telefono, come `mixTitle` della webapp.
    var title: String {
        switch kind {
        case .daily: return t("Daily Mix %@", name)
        case .artist: return t("Mix di %@", name)
        case .radio: return t("Radio di %@", name)
        case .discover: return t("Scoperta settimanale")
        case .radar: return t("Radar delle novità")
        case .genre: return t("Mix %@", name)
        case .repeat: return "On Repeat"
        case .rewind: return "Repeat Rewind"
        case .chart: return t("Top 50 - %@", name == "global" ? "Global" : Self.country(name, in: Bundle.main.preferredLocalizations.first ?? "it"))
        case .other: return name
        }
    }

    /// "Italia" da `it`. Nel titolo la lingua è quella dell'app, non quella del telefono se l'app non la parla.
    private static func country(_ code: String, in language: String) -> String {
        Locale(identifier: language).localizedString(forRegionCode: code.uppercased()) ?? code
    }

    /// Dove guarda Cerca: il titolo e, per una classifica, il paese in italiano e in inglese
    /// ("top 50 italy" la trova anche con l'app in italiano).
    var searchText: String {
        guard kind == .chart, name != "global" else { return title }
        return "\(title) \(Self.country(name, in: "it")) \(Self.country(name, in: "en"))"
    }

    var subtitle: String { artists.isEmpty ? "" : t("%@ e altri", artists.joined(separator: ", ")) }

    /// Il colore della fascia, sempre lo stesso per lo stesso mix (`mixColor`).
    var tintHex: UInt32 {
        let colors: [UInt32] = [0x1ED760, 0xFF6437, 0xF573A0, 0x4B9CFF, 0xFFC864, 0xB49BC8, 0x509BF5, 0xE8115B]
        var h: Int32 = 0
        for c in id.unicodeScalars { h = h &* 31 &+ Int32(truncatingIfNeeded: c.value) }
        return colors[Int(abs(Int64(h)) % Int64(colors.count))]
    }

    var asMix: Mix {
        Mix(id: id, title: title, subtitle: subtitle, source: .ruscello(id: id), coverArt: coverArt, tintHex: tintHex)
    }
}

struct Mixes: Codable, Equatable {
    var forYou: [RuscelloMix] = []
    var daily: [RuscelloMix] = []
    var artist: [RuscelloMix] = []
    var genre: [RuscelloMix] = []
    var saved: [RuscelloMix] = []
    /// On Repeat e Repeat Rewind.
    var `repeat`: [RuscelloMix] = []
    /// Le Top 50 di Spotify, tutti i paesi nell'ordine del server.
    var charts: [RuscelloMix] = []
    /// I salvati dei tipi nuovi: il server li tiene fuori da `saved`, che la 2.0.2 non saprebbe leggere.
    var savedMore: [RuscelloMix] = []

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // una chiave che manca (server o copia salvata più vecchi) è una fila vuota; un tipo sconosciuto si scarta
        func list(_ key: CodingKeys) throws -> [RuscelloMix] {
            (try c.decodeIfPresent([RuscelloMix].self, forKey: key) ?? []).filter { $0.kind != .other }
        }
        forYou = try list(.forYou)
        daily = try list(.daily)
        artist = try list(.artist)
        genre = try list(.genre)
        saved = try list(.saved)
        `repeat` = try list(.repeat)
        charts = try list(.charts)
        savedMore = try list(.savedMore)
    }
}

extension Mixes {
    /// I mix fatti per l'utente che una ricerca nomina, come `findMixes` della webapp (owner
    /// 12/10/2026: "top 50 italia" deve trovare la playlist, non i brani). `list`: ogni parola
    /// della ricerca sta nel titolo, senza badare ad accenti, maiuscole e punteggiatura; `top`: il
    /// risultato principale, quando la ricerca è il titolo intero o ha almeno due parole.
    func find(_ query: String) -> (list: [RuscelloMix], top: RuscelloMix?) {
        func fold(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
        let words = fold(query).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard !words.isEmpty else { return ([], nil) }
        var seen = Set<String>()
        let list = (forYou + self.repeat + daily + artist + genre + charts + saved + savedMore)
            .filter { seen.insert($0.id).inserted }
            .filter { mix in
                let text = fold(mix.searchText)
                return words.allSatisfy { text.contains($0) }
            }
        let exact = list.first { fold($0.title) == fold(query.trimmingCharacters(in: .whitespaces)) }
        return (list, exact ?? (words.count >= 2 ? list.first : nil))
    }
}

/// Un mix aperto: la card e i suoi brani.
struct MixDetail: Decodable {
    let id: String
    let kind: RuscelloMix.Kind
    let name: String
    let artists: [String]
    let coverArt: String?
    let songs: [Song]
    let saved: Bool

    var card: RuscelloMix { RuscelloMix(id: id, kind: kind, name: name, artists: artists, coverArt: coverArt) }
}

/// La Home composta dal server (`src/home.ts`).
struct RuscelloHome: Codable, Equatable {
    struct Lately: Codable, Equatable {
        var playlists: [String] = []
        var albums: [Album] = []
    }
    struct Pick: Codable, Equatable, Identifiable {
        let id: String
        let name: String
        let artist: String?
        let coverArt: String?
    }
    struct Because: Codable, Equatable, Identifiable {
        struct Seed: Codable, Equatable { let id: String; let name: String }
        let artist: Seed
        let artists: [Artist]
        var id: String { artist.id }
    }

    var recent: [Album] = []
    var frequent: [Album] = []
    var lately = Lately()
    var forYou: [Pick] = []
    var because: [Because] = []
    var charts: [Album] = []

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recent = try c.decodeIfPresent([Album].self, forKey: .recent) ?? []
        frequent = try c.decodeIfPresent([Album].self, forKey: .frequent) ?? []
        lately = try c.decodeIfPresent(Lately.self, forKey: .lately) ?? Lately()
        forYou = try c.decodeIfPresent([Pick].self, forKey: .forYou) ?? []
        because = try c.decodeIfPresent([Because].self, forKey: .because) ?? []
        charts = try c.decodeIfPresent([Album].self, forKey: .charts) ?? []
    }
}

/// Ascoltatori, foto, galleria, biografia e ascolti dei brani di un artista, da Spotify.
struct ArtistStats: Codable, Equatable {
    var listeners: Int?
    var avatar: String?
    var header: String?
    var gallery: [String]?
    var bio: String?
    var plays: [String: Int] = [:]

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        listeners = try c.decodeIfPresent(Int.self, forKey: .listeners)
        avatar = try c.decodeIfPresent(String.self, forKey: .avatar)
        header = try c.decodeIfPresent(String.self, forKey: .header)
        gallery = try c.decodeIfPresent([String].self, forKey: .gallery)
        bio = try c.decodeIfPresent(String.self, forKey: .bio)
        plays = try c.decodeIfPresent([String: Int].self, forKey: .plays) ?? [:]
    }

    var photos: [URL] {
        let list = gallery?.isEmpty == false ? gallery! : avatar.map { [$0] } ?? []
        return list.compactMap(URL.init(string:))
    }
}

extension RuscelloClient {
    func artistStats(_ id: String) async throws -> ArtistStats { try await get("artista/\(id)/ascolti") }

    func home(seeds: [String]) async throws -> RuscelloHome {
        try await get("home", query: seeds.prefix(10).map { URLQueryItem(name: "seme", value: $0) })
    }

    func mixes() async throws -> Mixes { try await get("mix") }

    func mix(_ id: String) async throws -> MixDetail { try await get("mix/\(id)") }
}
