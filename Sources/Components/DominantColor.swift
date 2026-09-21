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

        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }

        // Decodifica e analisi dei pixel fuori dal thread principale: sul
        // principale bloccavano lo scorrimento per un secondo buono a ogni
        // apertura di album o artista.
        let color = await Task.detached(priority: .userInitiated) { () -> Color? in
            guard let image = UIImage(data: data) else { return nil }
            return Self.extract(from: image)
        }.value
        guard let color else { return nil }

        cache[key] = color
        return color
    }

    /// Colore dominante *vivo*: non la media dei pixel, che su copertine scure
    /// restituisce sempre un grigio fangoso, ma il gruppo di tinte più presente
    /// fra quelle sature. È l'approccio che dà il rosso acceso su copertine
    /// come quella di "In Rainbows", dove la media darebbe marrone.
    nonisolated static func extract(from image: UIImage) -> Color? {
        guard let cgImage = image.cgImage else { return nil }

        let side = 40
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

        // I pixel vengono raggruppati per tonalità in 24 spicchi da 15°.
        // Ogni spicchio accumula un punteggio che premia saturazione e luminosità:
        // vince la tinta che colpisce l'occhio, non quella più diffusa.
        let bucketCount = 24
        var scores = [Double](repeating: 0, count: bucketCount)
        var hueSums = [Double](repeating: 0, count: bucketCount)
        var saturationSums = [Double](repeating: 0, count: bucketCount)
        var brightnessSums = [Double](repeating: 0, count: bucketCount)
        var weights = [Double](repeating: 0, count: bucketCount)
        var greyCount = 0.0
        var greyBrightness = 0.0

        for index in stride(from: 0, to: pixels.count, by: 4) {
            let red = Double(pixels[index]) / 255
            let green = Double(pixels[index + 1]) / 255
            let blue = Double(pixels[index + 2]) / 255

            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
            UIColor(red: red, green: green, blue: blue, alpha: 1)
                .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

            // Nero, bianco e grigi non danno tinta: si contano a parte.
            guard saturation > 0.20, brightness > 0.15, brightness < 0.98 else {
                greyCount += 1
                greyBrightness += brightness
                continue
            }

            let bucket = min(bucketCount - 1, Int(hue * CGFloat(bucketCount)))
            // Il peso cresce rapidamente con la saturazione: fra due tinte diffuse
            // in egual misura vince quella più accesa, che è il criterio dell'originale.
            let purity = Double(saturation)
            let weight = purity * purity * purity * Double(min(brightness * 1.5, 1))
            scores[bucket] += weight
            hueSums[bucket] += Double(hue) * weight
            saturationSums[bucket] += Double(saturation) * weight
            brightnessSums[bucket] += Double(brightness) * weight
            weights[bucket] += weight
        }

        guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }),
              weights[best] > 0,
              // Se la copertina è praticamente in scala di grigi non si inventa una tinta.
              scores[best] > greyCount * 0.02
        else {
            // Copertina senza colore: si usa un grigio della stessa luminosità.
            guard greyCount > 0 else { return nil }
            let level = min(max(greyBrightness / greyCount, 0.22), 0.42)
            return Color(UIColor(white: level, alpha: 1))
        }

        let weight = weights[best]
        let hue = hueSums[best] / weight
        let saturation = saturationSums[best] / weight
        let brightness = brightnessSums[best] / weight

        // Vincoli scelti perché il testo bianco resti leggibile sopra il gradiente,
        // lasciando però passare tinte decise.
        let adjusted = UIColor(
            hue: hue,
            saturation: min(max(saturation * 1.25, 0.62), 0.96),
            brightness: min(max(brightness, 0.38), 0.56),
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
            // La sfumatura scende per buona parte dello schermo e passa dal
            // colore a un tono smorzato prima di arrivare al fondo: nell'originale
            // la tinta non si spegne di colpo sotto la copertina.
            let height = max(0, proxy.size.height * 0.72 - scrollOffset * 0.5)
            ZStack(alignment: .top) {
                Theme.Color.base
                LinearGradient(
                    stops: [
                        .init(color: tint, location: 0),
                        .init(color: tint.opacity(0.75), location: 0.42),
                        .init(color: tint.opacity(0.28), location: 0.72),
                        .init(color: Theme.Color.base, location: 1)
                    ],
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
