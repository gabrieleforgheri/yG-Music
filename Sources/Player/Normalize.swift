import Foundation

/// Normalizzazione del volume, come "Normalizza il volume" di Spotify (webapp
/// `lib/normalize.ts`): ogni brano vicino allo stesso livello, dal ReplayGain di Deezer
/// (OpenSubsonic `replayGain.trackGain`, dB rispetto a -18 LUFS). I livelli di Spotify sono
/// obiettivi: Forte -11, Normale -14, Basso -19 LUFS, quindi il preamp è obiettivo + 18.
/// Solo verso il basso: alzare oltre 1 farebbe distorcere.
enum Loudness: String, CaseIterable, Identifiable {
    case loud, normal, quiet

    var id: String { rawValue }

    var title: String {
        switch self {
        case .loud: return "Forte"
        case .normal: return "Normale"
        case .quiet: return "Basso"
        }
    }

    var preamp: Double {
        switch self {
        case .loud: return 7
        case .normal: return 4
        case .quiet: return -1
        }
    }

    /// Mentre il guadagno di un brano arriva, o quando Deezer non ne ha: quello di un
    /// master moderno tipico, così non salta fuori.
    static let typicalGain: Double = -9

    func factor(gain: Double?) -> Float {
        Float(min(1, pow(10, ((gain ?? Self.typicalGain) + preamp) / 20)))
    }
}
