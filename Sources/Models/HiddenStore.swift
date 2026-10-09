import Foundation

/// I brani nascosti dell'utente su Ruscello (`/app/api/nascosti`, `lib/hidden.svelte.ts` della
/// webapp): "Nascondi brano" in un album o in una playlist (`salta:<id>`), "Posticipa"
/// (`rimanda`), "Escludi dal profilo dei gusti" (`gusto`, `gusto-playlist`).
/// Per ora il lettore lo legge per saltarli; i comandi per cambiarli arrivano con i menu.
@MainActor
final class HiddenStore: ObservableObject {
    static let shared = HiddenStore()

    struct Row: Decodable {
        struct Ref: Decodable { let id: String }
        let context: String
        let song: Ref?
        let playlist: Ref?
    }

    @Published private(set) var rows: [Row] = []
    @Published private(set) var snoozeDays = 30

    func load(_ ruscello: RuscelloClient?) async {
        guard let ruscello else { return rows = [] }
        struct Payload: Decodable { let rows: [Row]; let snoozeDays: Int? }
        guard let payload: Payload = try? await ruscello.get("nascosti") else { return }
        rows = payload.rows
        snoozeDays = payload.snoozeDays ?? snoozeDays
    }

    private func has(_ context: String, _ id: String) -> Bool {
        rows.contains { $0.context == context && ($0.song?.id == id || $0.playlist?.id == id) }
    }

    /// Nascosto in questo album o in questa playlist.
    func isHidden(in list: String?, songId: String) -> Bool {
        guard let list else { return false }
        return has("salta:\(list)", songId)
    }
}
