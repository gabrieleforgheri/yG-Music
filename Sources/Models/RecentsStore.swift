import Foundation

/// Cosa si è appena ascoltato su questo telefono, subito: il server conta un
/// ascolto solo dopo metà brano. Si ricorda da dove si è suonato (album,
/// playlist, artista, preferiti; da ricerca e generi l'album del brano) e gli
/// artisti, che la Home di yG Music manda al server come semi dei consigli.
/// Come `recents.svelte.ts` della webapp.
@MainActor
final class RecentsStore: ObservableObject {

    static let shared = RecentsStore()

    struct Item: Codable, Equatable, Identifiable {
        enum Kind: String, Codable { case album, playlist, artist, liked }
        let kind: Kind
        let id: String
        let title: String
        var subtitle: String?
        var cover: String?

        var key: String { kind.rawValue + id }
    }

    struct Person: Codable, Equatable {
        let id: String
        let name: String
    }

    private struct Saved: Codable {
        var items: [Item] = []
        var artists: [String] = []
        var people: [Person] = []
    }

    @Published private(set) var items: [Item] = []
    /// Id degli artisti appena ascoltati, il più recente per primo.
    @Published private(set) var artists: [String] = []
    @Published private(set) var people: [Person] = []

    private let key = "recenti"
    /// Vera durante una sessione privata: niente traccia nemmeno sul telefono.
    var isPaused: () -> Bool = { false }

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            items = saved.items
            artists = saved.artists
            people = saved.people
        }
    }

    func record(_ song: Song, context: PlaybackContext, playlistCover: String? = nil) {
        guard !isPaused() else { return }
        let item: Item?
        switch context.kind {
        case .playlist where context.id != nil:
            item = Item(kind: .playlist, id: context.id!, title: context.title, cover: playlistCover ?? song.coverArt)
        case .artist where context.id != nil:
            item = Item(kind: .artist, id: context.id!, title: context.title, cover: context.id)
        case .liked:
            item = Item(kind: .liked, id: "liked", title: context.title)
        case .album where context.id != nil:
            item = Item(kind: .album, id: context.id!, title: context.title, subtitle: song.artist, cover: song.coverArt)
        default:
            item = song.albumId.map { Item(kind: .album, id: $0, title: song.album ?? "", subtitle: song.artist, cover: song.coverArt) }
        }
        if let item {
            items = Array(([item] + items.filter { $0.key != item.key }).prefix(20))
        }
        if let artistId = song.artistId {
            artists = Array(([artistId] + artists.filter { $0 != artistId }).prefix(10))
            if let name = song.artist {
                people = Array(([Person(id: artistId, name: name)] + people.filter { $0.id != artistId }).prefix(10))
            }
        }
        save()
    }

    func clear() {
        items = []
        artists = []
        people = []
        UserDefaults.standard.removeObject(forKey: key)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(Saved(items: items, artists: artists, people: people)) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
