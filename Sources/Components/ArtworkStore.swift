import SwiftUI
import UIKit

/// Deposito delle copertine, in memoria e su disco.
///
/// `AsyncImage` non conserva nulla fra una comparsa e l'altra: aprendo un
/// album si vedeva per un istante la nota musicale anche se la miniatura era
/// già stata mostrata altrove. Qui ogni immagine scaricata resta disponibile
/// per sempre, e le misure più grandi vengono anticipate appena si conosce
/// la copertina, così l'intestazione le trova già pronte.
@MainActor
final class ArtworkStore: ObservableObject {

    static let shared = ArtworkStore()

    private let memory = NSCache<NSString, UIImage>()
    private let directory: URL
    /// Scaricamenti in corso, per non chiedere due volte la stessa immagine.
    private var inFlight: Set<String> = []

    /// Misure precaricate in sottofondo, in pixel, dalla più piccola.
    static let preloadSteps = [160, 400, 900]

    init() {
        memory.countLimit = 600
        memory.totalCostLimit = 120 << 20
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    // MARK: Lettura

    private func key(_ url: URL) -> String {
        // La parte di autenticazione cambia fra le sessioni: si tiene solo
        // ciò che identifica l'immagine.
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        let id = components.queryItems?.first { $0.name == "id" }?.value ?? ""
        let size = components.queryItems?.first { $0.name == "size" }?.value ?? ""
        return id.isEmpty ? url.absoluteString : "\(id)@\(size)"
    }

    private func fileURL(for key: String) -> URL {
        let safe = key.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return directory.appendingPathComponent(safe)
    }

    /// Immagine già disponibile, senza rete.
    func cached(_ url: URL) -> UIImage? {
        let k = key(url)
        if let image = memory.object(forKey: k as NSString) { return image }
        if let data = try? Data(contentsOf: fileURL(for: k)), let image = UIImage(data: data)?.preparingForDisplay() {
            memory.setObject(image, forKey: k as NSString, cost: data.count)
            return image
        }
        return nil
    }

    /// Immagine pronta o scaricata ora.
    func image(for url: URL) async -> UIImage? {
        if let image = cached(url) { return image }
        let k = key(url)
        guard !inFlight.contains(k) else {
            // Qualcun altro la sta già scaricando: si aspetta che arrivi.
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(75))
                if let image = cached(url) { return image }
            }
            return nil
        }
        inFlight.insert(k)
        defer { inFlight.remove(k) }

        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode)
        else { return nil }

        // Decodifica in sottofondo, già pronta per il disegno: decodificare sul
        // thread principale al momento del disegno fa saltare lo scorrimento.
        let file = fileURL(for: k)
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            try? data.write(to: file, options: .atomic)
            return UIImage(data: data)?.preparingForDisplay()
        }.value
        guard let image else { return nil }

        memory.setObject(image, forKey: k as NSString, cost: data.count)
        return image
    }

    // MARK: Anticipo

    /// Scarica in sottofondo le misure più grandi di una copertina, così le
    /// pagine di dettaglio la trovano già pronta.
    func preload(_ coverArt: String?, client: SubsonicClient?) {
        guard let coverArt, !coverArt.isEmpty, let client else { return }
        Task.detached(priority: .utility) { [weak self] in
            for pixels in Self.preloadSteps {
                let points = CGFloat(pixels) / UIScreen.main.scale
                guard let url = client.coverArtURL(coverArt, size: points) else { continue }
                _ = await self?.image(for: url)
            }
        }
    }

    /// Anticipa le copertine di un elenco, ad esempio una pagina di album.
    func preload(_ coverArts: [String?], client: SubsonicClient?) {
        for cover in coverArts.prefix(30) { preload(cover, client: client) }
    }
}
