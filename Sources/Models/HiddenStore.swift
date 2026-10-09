import Foundation

/// I brani nascosti dell'utente su Ruscello (`/app/api/nascosti`, `lib/hidden.svelte.ts` della
/// webapp): "Nascondi brano" in un album o in una playlist (`salta:<id>`), "Posticipa"
/// (`rimanda`), "Escludi dal profilo dei gusti" (`gusto`, `gusto-playlist`).
/// Il lettore li salta, le liste li mostrano in grigio, il menu di un brano li cambia.
@MainActor
final class HiddenStore: ObservableObject {
    static let shared = HiddenStore()

    struct Row: Decodable {
        struct Ref: Decodable { let id: String }
        let context: String
        var song: Ref? = nil
        var playlist: Ref? = nil
    }

    private var ruscello: RuscelloClient?

    @Published private(set) var rows: [Row] = []
    @Published private(set) var snoozeDays = 30

    func load(_ ruscello: RuscelloClient?) async {
        self.ruscello = ruscello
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
    func isSnoozed(_ songId: String) -> Bool { has("rimanda", songId) }
    func isTasteExcluded(_ songId: String) -> Bool { has("gusto", songId) }
    func isPlaylistTasteExcluded(_ id: String) -> Bool { has("gusto-playlist", id) }

    /// Una playlist propria che non orienta più i consigli.
    func togglePlaylistTaste(_ id: String) {
        toggle("gusto-playlist", id, on: t("Escluso dal tuo profilo dei gusti"), off: t("Di nuovo nel tuo profilo dei gusti"))
    }

    /// Cambia una voce: l'interfaccia subito, poi il server, con Annulla nel toast.
    private func toggle(_ context: String, _ id: String, on: String, off: String) {
        guard let ruscello else { return }
        let wasOn = has(context, id)
        let before = rows
        let isPlaylist = context == "gusto-playlist"
        rows = wasOn
            ? rows.filter { !($0.context == context && ($0.song?.id == id || $0.playlist?.id == id)) }
            : [Row(context: context, song: isPlaylist ? nil : .init(id: id), playlist: isPlaylist ? .init(id: id) : nil)] + rows
        Task {
            do {
                try await ruscello.send(wasOn ? "DELETE" : "POST", "nascosti", json: ["contesto": context, "id": id])
                toast(wasOn ? off : on) { [weak self] in self?.toggle(context, id, on: on, off: off) }
            } catch {
                rows = before
                toast(t("Non è stato possibile salvare"))
            }
        }
    }

    /// "Nascondi il brano" in un album o in una playlist: lì resta in grigio e si salta.
    func toggleHidden(in list: (id: String, title: String), song: Song) {
        toggle("salta:\(list.id)", song.id, on: t("Brano nascosto in %@", list.title), off: t("Brano di nuovo visibile in %@", list.title))
    }

    /// "Posticipa": fuori da consigli, Smart Shuffle, mix, radio e Autoplay per `snoozeDays`.
    func toggleSnooze(_ song: Song) {
        toggle("rimanda", song.id, on: t("Posticipato per %lld giorni", snoozeDays), off: t("Posticipo annullato"))
    }

    /// "Escludi dal profilo dei gusti": il brano non orienta più i consigli.
    func toggleTaste(_ song: Song) {
        toggle("gusto", song.id, on: t("Escluso dal tuo profilo dei gusti"), off: t("Di nuovo nel tuo profilo dei gusti"))
    }
}
