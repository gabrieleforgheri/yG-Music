import SwiftUI

/// Copertina con caricamento asincrono, dissolvenza in entrata e segnaposto scuro.
/// Chiede al server l'immagine già alla dimensione giusta per non sprecare banda.
struct Artwork: View {

    @EnvironmentObject private var session: AppSession

    let coverArt: String?
    var size: CGFloat
    var cornerRadius: CGFloat = Theme.Metric.artworkRadius
    /// Le foto degli artisti sono circolari, le copertine no.
    var isCircular: Bool = false
    var placeholderSymbol: String = "music.note"

    @State private var loaded = false

    var body: some View {
        shape
            .fill(Theme.Color.artworkPlaceholder)
            .frame(width: size, height: size)
            .overlay {
                if let url = session.client?.coverArtURL(coverArt, size: size) {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        case .failure:
                            placeholder
                        case .empty:
                            placeholder
                        @unknown default:
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .frame(width: size, height: size)
            .clipShape(shape)
    }

    private var shape: AnyShape {
        isCircular
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        Image(systemName: placeholderSymbol)
            .font(.system(size: size * 0.32, weight: .regular))
            .foregroundStyle(Theme.Color.textTertiary)
    }
}
