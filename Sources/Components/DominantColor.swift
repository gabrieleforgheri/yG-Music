import SwiftUI
import UIKit

/// Ricava dalla copertina il colore che tinge l'intestazione di album, playlist e artisti.
/// Spotify sfuma dall'alto un colore estratto dall'immagine: qui si prende la media
/// dei pixel della metà superiore, poi la si porta a saturazione e luminosità utilizzabili
/// su fondo scuro con testo bianco.
@MainActor
final class DominantColorCache: ObservableObject {

    static let shared = DominantColorCache()

    private var cache: [String: Color] = [:]
    private var inFlight: Set<String> = []

    /// Colore già noto per una copertina, se calcolato in precedenza.
    func cached(for key: String?) -> Color? {
        guard let key else { return nil }
        return cache[key]
    }

    /// Calcola il colore e lo pubblica; le richieste ripetute per la stessa chiave vengono ignorate.
    func resolve(key: String?, url: URL?) async -> Color? {
        guard let key, let url else { return nil }
        if let existing = cache[key] { return existing }
        guard !inFlight.contains(key) else { return nil }
        inFlight.insert(key)
        defer { inFlight.remove(key) }

        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data),
              let color = Self.extract(from: image)
        else { return nil }

        cache[key] = color
        return color
    }

    /// Media dei pixel della metà alta dell'immagine, riscalata a 24×24 per costare poco.
    nonisolated static func extract(from image: UIImage) -> Color? {
        guard let cgImage = image.cgImage else { return nil }

        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        var totalR = 0.0, totalG = 0.0, totalB = 0.0
        var counted = 0.0
        // Solo la metà superiore: è la parte che finisce sotto il gradiente.
        for y in 0..<(side / 2) {
            for x in 0..<side {
                let offset = (y * side + x) * 4
                let r = Double(pixels[offset]) / 255
                let g = Double(pixels[offset + 1]) / 255
                let b = Double(pixels[offset + 2]) / 255
                // I pixel quasi neri o quasi bianchi non danno tinta: si scartano.
                let maxComponent = max(r, g, b)
                let minComponent = min(r, g, b)
                guard maxComponent > 0.08, minComponent < 0.96 else { continue }
                totalR += r; totalG += g; totalB += b; counted += 1
            }
        }
        guard counted > 0 else { return nil }

        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: totalR / counted, green: totalG / counted, blue: totalB / counted, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

        // Vincoli scelti perché il testo bianco resti leggibile sopra il gradiente.
        let adjusted = UIColor(
            hue: hue,
            saturation: min(max(saturation, 0.35), 0.72),
            brightness: min(max(brightness, 0.28), 0.52),
            alpha: 1
        )
        return Color(adjusted)
    }
}

/// Sfondo delle pagine di dettaglio: tinta della copertina in alto che sfuma nel fondo base.
struct DetailBackground: View {

    var tint: Color
    /// Quanto è stata scorsa la pagina: il gradiente si accorcia mentre si sale.
    var scrollOffset: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let height = max(0, 340 - scrollOffset * 0.5)
            ZStack(alignment: .top) {
                Theme.Color.base
                LinearGradient(
                    colors: [tint, tint.opacity(0.55), Theme.Color.base],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: height)
                .frame(width: proxy.size.width)
            }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.4), value: tint)
    }
}
