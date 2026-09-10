import SwiftUI

/// Risolve e ricorda l'immagine di un artista.
///
/// Su Navidrome le foto degli artisti non passano da `getCoverArt`, che per loro
/// può non avere la miniatura in cache e risponde con un errore. Anche
/// `artistImageUrl` e la versione piccola di `getArtistInfo2` possono fallire:
/// l'unica sempre disponibile è l'immagine grande. Viene chiesta una volta per
/// artista e poi riusata; le immagini vere restano nella cache di rete.
@MainActor
final class ArtistImageCache: ObservableObject {

    static let shared = ArtistImageCache()

    @Published private(set) var images: [String: URL] = [:]
    /// Artisti per cui il server non ha alcuna immagine: non si richiede più.
    private var missing: Set<String> = []
    private var pending: Set<String> = []

    func image(for artistId: String) -> URL? { images[artistId] }

    func load(artistId: String, client: SubsonicClient?) async {
        guard !artistId.isEmpty,
              images[artistId] == nil,
              !missing.contains(artistId),
              !pending.contains(artistId),
              let client
        else { return }

        pending.insert(artistId)
        defer { pending.remove(artistId) }

        guard let info = try? await client.artistInfo(id: artistId),
              let raw = info.largeImageUrl ?? info.mediumImageUrl ?? info.smallImageUrl,
              let url = URL(string: raw)
        else {
            missing.insert(artistId)
            return
        }
        images[artistId] = url
    }
}

/// Tondo con la foto dell'artista, o l'iniziale quando il server non ne ha una.
struct ArtistAvatar: View {

    @EnvironmentObject private var session: AppSession
    @StateObject private var cache = ArtistImageCache.shared

    let artistId: String?
    var size: CGFloat

    var body: some View {
        Artwork(
            coverArt: nil,
            remoteURL: artistId.flatMap { cache.image(for: $0) },
            size: size,
            isCircular: true,
            placeholderSymbol: "person.fill"
        )
        .task(id: artistId) {
            guard let artistId else { return }
            await cache.load(artistId: artistId, client: session.client)
        }
    }
}
