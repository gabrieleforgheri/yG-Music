import Foundation

/// Una voce delle ricerche recenti.
///
/// Nell'originale la cronologia non è fatta di parole digitate ma dei contenuti
/// aperti: brano, album, artista o playlist, con copertina e sottotitolo.
struct RecentSearchItem: Codable, Identifiable, Hashable {

    enum Kind: String, Codable {
        case song, album, artist, playlist

        var label: String {
            switch self {
            case .song: return "Brano"
            case .album: return "Album"
            case .artist: return "Artista"
            case .playlist: return "Playlist"
            }
        }

        var placeholderSymbol: String {
            switch self {
            case .artist: return "person.fill"
            case .playlist: return "music.note.list"
            default: return "music.note"
            }
        }
    }

    let id: String
    let kind: Kind
    let title: String
    /// Riga sotto il titolo, già composta ("Brano • Radiohead").
    let subtitle: String
    let coverArt: String?

    var isCircular: Bool { kind == .artist }

    // MARK: Costruttori

    init(song: Song) {
        id = song.id
        kind = .song
        title = song.title
        subtitle = [t("Brano"), song.artist ?? ""].filter { !$0.isEmpty }.joined(separator: " • ")
        coverArt = song.coverArt
    }

    init(album: Album) {
        id = album.id
        kind = .album
        title = album.name
        subtitle = [t("Album"), album.artist ?? ""].filter { !$0.isEmpty }.joined(separator: " • ")
        coverArt = album.coverArt
    }

    init(artist: Artist) {
        id = artist.id
        kind = .artist
        title = artist.name
        subtitle = t("Artista")
        coverArt = artist.coverArt
    }

    init(playlist: Playlist) {
        id = playlist.id
        kind = .playlist
        title = playlist.name
        subtitle = t("Playlist")
        coverArt = playlist.coverArt
    }

    /// Destinazione da aprire toccando la voce.
    var route: Route {
        switch kind {
        case .album, .song: return .album(id: id, title: title)
        case .artist: return .artist(id: id, name: title)
        case .playlist: return .playlist(id: id, name: title)
        }
    }
}
