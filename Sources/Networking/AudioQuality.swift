import Foundation

/// Qualità di streaming, esposta nelle impostazioni come su Spotify.
/// `lossless` chiede il file originale senza transcodifica.
enum AudioQuality: String, CaseIterable, Codable, Identifiable {
    case low
    case normal
    case high
    case lossless

    var id: String { rawValue }

    /// Bitrate massimo richiesto al server; `nil` significa nessuna transcodifica.
    var maxBitRate: Int? {
        switch self {
        case .low: return 96
        case .normal: return 160
        case .high: return 320
        case .lossless: return nil
        }
    }

    var title: String {
        switch self {
        case .low: return "Bassa"
        case .normal: return "Normale"
        case .high: return "Alta"
        case .lossless: return "Molto alta"
        }
    }

    var detail: String {
        switch self {
        case .low: return "Circa 96 kbit/s"
        case .normal: return "Circa 160 kbit/s"
        case .high: return "Circa 320 kbit/s"
        case .lossless: return "File originale, senza conversione. Consigliata: evita che un brano riparta da capo."
        }
    }
}
