import Foundation

/// Sessione privata, come Spotify (webapp `lib/private.svelte.ts`): su questo telefono quello
/// che suona non conta. Il server lo sa da `privata=1` (niente ascolti, quindi niente
/// cronologia, statistiche, consigli e mix da lì) e i recenti dell'app non si scrivono.
/// Finisce da sola dopo 6 ore.
@MainActor
final class PrivateSession: ObservableObject {
    static let shared = PrivateSession()

    private static let key = "sessionePrivata"
    @Published private(set) var until: Date?

    init() {
        let saved = UserDefaults.standard.double(forKey: Self.key)
        until = saved > 0 ? Date(timeIntervalSince1970: saved) : nil
    }

    /// ponytail: la scadenza si legge qui, l'interruttore si aggiorna alla prossima apertura.
    var isOn: Bool { (until ?? .distantPast) > Date() }

    func set(_ on: Bool) {
        until = on ? Date().addingTimeInterval(6 * 3600) : nil
        if let until { UserDefaults.standard.set(until.timeIntervalSince1970, forKey: Self.key) }
        else { UserDefaults.standard.removeObject(forKey: Self.key) }
    }
}
