import PhotosUI
import SwiftUI

/// Sceglie un'immagine dalla libreria foto e la prepara per il caricamento.
///
/// L'immagine viene portata a un lato ragionevole e ricompressa: mandare al
/// server uno scatto da dodici megapixel per una copertina non ha senso.
@MainActor
final class CoverPicker: ObservableObject {

    @Published var selection: PhotosPickerItem? {
        didSet { Task { await prepare() } }
    }
    /// Immagine pronta da inviare, come dati JPEG.
    @Published private(set) var preparedData: Data?
    @Published private(set) var isPreparing = false

    /// Lato massimo dell'immagine inviata al server.
    private let maxSide: CGFloat = 1024

    private func prepare() async {
        guard let selection else { return }
        isPreparing = true
        defer { isPreparing = false }

        guard let raw = try? await selection.loadTransferable(type: Data.self),
              let image = UIImage(data: raw)
        else {
            preparedData = nil
            return
        }
        preparedData = Self.resized(image, maxSide: maxSide)
    }

    func reset() {
        selection = nil
        preparedData = nil
    }

    /// Riduce l'immagine mantenendo le proporzioni e la ricomprime.
    nonisolated static func resized(_ image: UIImage, maxSide: CGFloat) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }

        let scale = min(1, maxSide / longest)
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let scaled = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return scaled.jpegData(compressionQuality: 0.85)
    }
}
