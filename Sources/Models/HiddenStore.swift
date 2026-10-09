import Foundation

/// I brani nascosti dell'utente su Ruscello (`/app/api/nascosti`, `lib/hidden.svelte.ts` della
/// webapp): "Nascondi brano" in un album o in una playlist (`salta:<id>`), "Posticipa"
/// (`rimanda`), "Escludi dal profilo dei gusti" (`gusto`, `gusto-playlist`), e i consigli dello
/// Smart Shuffle tolti col "−" (contesto = id della playlist).
/// Il lettore li salta, le liste li mostrano in grigio, il menu di un brano li cambia.
@MainActor
final class HiddenStore: ObservableObject {
    static let shared = HiddenStore()

    struct Row: Decodable, Identifiable {
        struct PlaylistRef: Decodable { let id: String; var name: String? = nil }
        let context: String
        var song: Song? = nil
        var playlist: PlaylistRef? = nil
        /// Il nome dell'album o della playlist di un `salta:`.
        var `where`: String? = nil

        var targetId: String { song?.id ?? playlist?.id ?? "" }
        var id: String { context + targetId }
    }

    @Published private(set) var rows: [Row] = []
    @Published private(set) var isLoaded = false
    @Published private(set) var snoozeDays = 30

    private var ruscello: RuscelloClient?

    func load(_ ruscello: RuscelloClient?) async {
        self.ruscello = ruscello
        guard let ruscello else { return rows = [] }
        struct Payload: Decodable { let rows: [Row]; let snoozeDays: Int? }
        guard let payload: Payload = try? await ruscello.get("nascosti") else { return }
        rows = payload.rows
        snoozeDays = payload.snoozeDays ?? snoozeDays
        isLoaded = true
    }

    private func has(_ context: String, _ id: String) -> Bool {
        rows.contains { $0.context == context && $0.targetId == id }
    }

    /// Nascosto in questo album o in questa playlist.
    func isHidden(in list: String?, songId: String) -> Bool {
        guard let list else { return false }
        return has("salta:\(list)", songId)
    }
    func isSnoozed(_ songId: String) -> Bool { has("rimanda", songId) }
    func isTasteExcluded(_ songId: String) -> Bool { has("gusto", songId) }
    func isPlaylistTasteExcluded(_ id: String) -> Bool { has("gusto-playlist", id) }

    /// Cambia una voce: l'interfaccia subito, poi il server, con Annulla nel toast.
    private func toggle(_ row: Row, on: String, off: String) {
        guard let ruscello else { return }
        let wasOn = has(row.context, row.targetId)
        let before = rows
        rows = wasOn ? rows.filter { $0.id != row.id } : [row] + rows
        Task {
            do {
                try await ruscello.send(wasOn ? "DELETE" : "POST", "nascosti", json: ["contesto": row.context, "id": row.targetId])
                toast(wasOn ? off : on) { [weak self] in self?.toggle(row, on: on, off: off) }
            } catch {
                rows = before
                toast(t("Non è stato possibile salvare"))
            }
        }
    }

    /// "Nascondi il brano" in un album o in una playlist: lì resta in grigio e si salta.
    func toggleHidden(in list: (id: String, title: String), song: Song) {
        toggle(Row(context: "salta:\(list.id)", song: song, where: list.title),
               on: t("Brano nascosto in %@", list.title), off: t("Brano di nuovo visibile in %@", list.title))
    }

    /// "Posticipa": fuori da consigli, Smart Shuffle, mix, radio e Autoplay per `snoozeDays`.
    func toggleSnooze(_ song: Song) {
        toggle(Row(context: "rimanda", song: song), on: t("Posticipato per %lld giorni", snoozeDays), off: t("Posticipo annullato"))
    }

    /// "Escludi dal profilo dei gusti": il brano non orienta più i consigli.
    func toggleTaste(_ song: Song) {
        toggle(Row(context: "gusto", song: song), on: t("Escluso dal tuo profilo dei gusti"), off: t("Di nuovo nel tuo profilo dei gusti"))
    }

    /// Una playlist propria che non orienta più i consigli.
    func togglePlaylistTaste(_ id: String, name: String? = nil) {
        toggle(Row(context: "gusto-playlist", playlist: .init(id: id, name: name)),
               on: t("Escluso dal tuo profilo dei gusti"), off: t("Di nuovo nel tuo profilo dei gusti"))
    }

    /// "Mostra" / "Includi" dalla pagina Brani nascosti: toglie la voce, qualunque sia.
    func restore(_ row: Row) {
        if row.playlist != nil { return togglePlaylistTaste(row.targetId, name: row.playlist?.name) }
        guard let song = row.song else { return }
        switch row.context {
        case "rimanda": toggleSnooze(song)
        case "gusto": toggleTaste(song)
        case let context where context.hasPrefix("salta:"):
            toggleHidden(in: (String(context.dropFirst(6)), row.where ?? ""), song: song)
        default:
            // un consiglio dello Smart Shuffle tolto col "−": torna consigliabile, senza toast
            let before = rows
            rows.removeAll { $0.id == row.id }
            Task {
                do { try await ruscello?.send("DELETE", "nascosti", json: ["contesto": row.context, "id": song.id]) } catch {
                    rows = before
                    toast(t("Non è stato possibile salvare"))
                }
            }
        }
    }
}
