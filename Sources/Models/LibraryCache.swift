import Foundation

/// Copia su disco di quello che il server ha già raccontato.
///
/// All'avvio l'app mostrava per un istante playlist vuote e senza copertina,
/// e un singhiozzo del server bastava a svuotare la Home. Qui si conserva
/// l'ultima risposta buona e la si mostra subito, mentre il server viene
/// interrogato in sottofondo.
actor LibraryCache {

    static let shared = LibraryCache()

    /// Nomi dei ripiani conservati.
    enum Slot: String {
        case likedSongs, savedAlbums, followedArtists, playlists
        case homeRecent, homeFrequent, homeNewest, homeGenreShelves, homeMixes
        case ygHome, savedMixes
    }

    private let directory: URL

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("library", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func url(for slot: Slot) -> URL {
        directory.appendingPathComponent("\(slot.rawValue).json")
    }

    func save<Value: Encodable>(_ value: Value, in slot: Slot) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url(for: slot), options: .atomic)
    }

    func load<Value: Decodable>(_ type: Value.Type, from slot: Slot) -> Value? {
        guard let data = try? Data(contentsOf: url(for: slot)) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// Ripulisce tutto: usato uscendo dall'account.
    func clear() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}
