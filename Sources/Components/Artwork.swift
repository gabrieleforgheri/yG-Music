import SwiftUI

/// Copertina con caricamento asincrono, dissolvenza in entrata e segnaposto scuro.
/// Chiede al server l'immagine già alla dimensione giusta per non sprecare banda.
struct Artwork: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var downloads: DownloadManager

    let coverArt: String?
    /// Indirizzo diretto dell'immagine, usato quando non passa da `getCoverArt`.
    /// Serve per le foto degli artisti: su Navidrome `getCoverArt` per gli artisti
    /// può non avere la miniatura in cache, mentre `artistImageUrl` risponde sempre.
    var remoteURL: URL? = nil
    var size: CGFloat
    var cornerRadius: CGFloat = Theme.Metric.artworkRadius
    /// Le foto degli artisti sono circolari, le copertine no.
    var isCircular: Bool = false
    var placeholderSymbol: String = "music.note"

    @State private var image: UIImage?

    var body: some View {
        shape
            .fill(Theme.Color.artworkPlaceholder)
            .frame(width: size, height: size)
            .overlay {
                if let image = image ?? alreadyInMemory {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                } else {
                    placeholder
                }
            }
            .frame(width: size, height: size)
            .clipShape(shape)
            .task(id: identity) { await load() }
    }

    /// Copia già in memoria, usata al primo fotogramma: `.task` parte dopo il
    /// primo disegno, e senza questa una copertina già scaricata compariva un
    /// attimo dopo il resto, per esempio dentro una tendina che sta salendo.
    private var alreadyInMemory: UIImage? {
        guard let url, !url.isFileURL else { return nil }
        let store = ArtworkStore.shared
        return store.cached(url) ?? nearestCached(store)
    }

    /// Cambia quando cambia l'immagine da mostrare o la misura richiesta.
    private var identity: String {
        "\(coverArt ?? "")|\(remoteURL?.absoluteString ?? "")|\(Int(size))"
    }

    private var url: URL? {
        downloads.localArtworkURL(for: coverArt)
            ?? remoteURL
            ?? session.client?.coverArtURL(coverArt, size: size)
    }

    /// Prima la copia già pronta, anche a una misura diversa; poi quella giusta.
    private func load() async {
        guard let url else {
            image = nil
            return
        }
        let store = ArtworkStore.shared

        // Se è un file locale si legge direttamente.
        if url.isFileURL {
            image = UIImage(contentsOfFile: url.path)
            return
        }

        if let ready = store.cached(url) {
            image = ready
        } else if let fallback = nearestCached(store) {
            // Una misura diversa già in mano evita il vuoto mentre arriva quella giusta.
            image = fallback
        } else {
            image = nil
        }

        if let loaded = await store.image(for: url) {
            withAnimation(.easeOut(duration: image == nil ? 0.2 : 0)) { image = loaded }
        }
        // Le misure più grandi si anticipano per le pagine di dettaglio.
        store.preload(coverArt, client: session.client)
    }

    /// Qualsiasi misura già scaricata della stessa copertina.
    private func nearestCached(_ store: ArtworkStore) -> UIImage? {
        guard let coverArt, let client = session.client else { return nil }
        for pixels in ArtworkStore.preloadSteps.reversed() {
            let points = CGFloat(pixels) / UIScreen.main.scale
            if let candidate = client.coverArtURL(coverArt, size: points),
               let ready = store.cached(candidate) {
                return ready
            }
        }
        return nil
    }

    /// Le foto degli artisti seguono la forma scelta dal tema.
    private var shape: AnyShape {
        guard isCircular else {
            return AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        return Theme.layout.artistShape == .circle
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
    }

    private var placeholder: some View {
        Image(systemName: placeholderSymbol)
            .font(Typography.system(size * 0.32, .regular))
            .foregroundStyle(Theme.Color.textTertiary)
    }
}
