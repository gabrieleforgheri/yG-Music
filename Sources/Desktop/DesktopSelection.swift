import GameController
import SwiftUI

/// Una riga di una lista di brani che sul Mac si può selezionare.
struct SongSelect {
    /// La lista a cui appartiene ("playlist:<id>", "album:<id>", "liked").
    let list: String
    let row: Int
    /// I brani della lista, nell'ordine in cui si vedono.
    let songs: () -> [Song]
    /// Come togliere delle righe da questa playlist, quando è propria.
    var remove: (([Int]) -> Void)? = nil
}

/// Le righe selezionate sul Mac, come Spotify desktop (webapp `selection.svelte.ts`):
/// un clic sceglie, il doppio clic suona; tasto destro, "⋯" e trascinamento valgono
/// per tutti i brani scelti. Una lista alla volta; cambiando pagina si svuota.
@MainActor
final class DesktopSelection: ObservableObject {

    static let shared = DesktopSelection()

    /// I brani del menu di più righe: lo mostra `DesktopShell`.
    struct Batch: Identifiable {
        let id = UUID()
        let songs: [Song]
        let remove: (() -> Void)?
    }

    @Published private(set) var list: String?
    @Published private(set) var rows: Set<Int> = []
    @Published var menu: Batch?

    private var anchor = -1
    private var songs: () -> [Song] = { [] }
    private var remove: (([Int]) -> Void)?
    /// Il menu della pagina per la riga dell'ultimo clic (⌥J con una riga sola).
    private var singleMenu: (() -> Void)?
    private var lastClick: (list: String, row: Int, at: Date)?

    func isOn(_ select: SongSelect) -> Bool { list == select.list && rows.contains(select.row) }

    var sorted: [Int] { rows.sorted() }

    var picked: [Song] {
        let all = songs()
        return sorted.compactMap { all.indices.contains($0) ? all[$0] : nil }
    }

    func clear() {
        if !rows.isEmpty { rows = [] }
        anchor = -1
    }

    /// Il clic su una riga. Vero se è il secondo di un doppio clic: la riga va suonata.
    func click(_ select: SongSelect, menu: (() -> Void)? = nil) -> Bool {
        singleMenu = menu
        let now = Date()
        if let last = lastClick, last.list == select.list, last.row == select.row, now.timeIntervalSince(last.at) < 0.4 {
            lastClick = nil
            return true
        }
        lastClick = (select.list, select.row, now)
        let same = list == select.list
        let next = Self.pick(same ? rows : [], anchor: same ? anchor : -1, row: select.row, shift: Self.isDown(.shift), command: Self.isDown(.command))
        adopt(select)
        rows = next.rows
        anchor = next.anchor
        return false
    }

    /// Tasto destro o trascinamento su una riga fuori dalla selezione: quella riga sola.
    private func hold(_ select: SongSelect) {
        guard !isOn(select) else { return }
        adopt(select)
        rows = [select.row]
        anchor = select.row
    }

    private func adopt(_ select: SongSelect) {
        list = select.list
        songs = select.songs
        remove = select.remove
    }

    /// Il menu di una riga: con più brani scelti è quello comune (vero), con uno
    /// solo resta quello della pagina (falso).
    func opensBatchMenu(_ select: SongSelect) -> Bool {
        hold(select)
        guard rows.count > 1 else { return false }
        let at = sorted
        let remove = remove
        menu = Batch(songs: picked, remove: remove.map { take in { take(at) } })
        return true
    }

    // MARK: Tasti (`DesktopKeys`)

    /// ⌘A: tutte le righe della lista che ha la selezione.
    func selectAll() {
        let count = songs().count
        guard list != nil, count > 0 else { return }
        rows = Set(0..<count)
        anchor = 0
    }

    /// Canc: toglie le righe scelte dalla playlist della pagina, se è propria.
    func removeSelected() {
        guard !rows.isEmpty, let remove else { return }
        remove(sorted)
    }

    /// ⌥J: il menu delle righe scelte, vicino al puntatore.
    func openMenu() {
        guard !rows.isEmpty else { return }
        if rows.count == 1 { return singleMenu?() ?? () }
        let at = sorted
        let remove = remove
        menu = Batch(songs: picked, remove: remove.map { take in { take(at) } })
    }

    // MARK: Trascinamento

    private static let prefix = "yg-songs:"

    /// Quello che si trascina: gli id dei brani scelti.
    func dragPayload(_ select: SongSelect) -> String {
        hold(select)
        let ids = picked.map(\.id)
        if let data = try? JSONEncoder().encode(ids), let json = String(data: data, encoding: .utf8) {
            return Self.prefix + json
        }
        return Self.prefix + ids.joined(separator: "\n")
    }

    /// L'etichetta sotto il puntatore: il titolo, o quanti sono.
    var dragLabel: String {
        let songs = picked
        return songs.count == 1 ? songs[0].title : tCount(songs.count, one: "1 brano", many: "%lld brani")
    }

    static func songIds(in items: [String]) -> [String] {
        guard let item = items.first(where: { $0.hasPrefix(prefix) }) else { return [] }
        let raw = String(item.dropFirst(prefix.count))
        if let data = raw.data(using: .utf8), let decoded = try? JSONDecoder().decode([String].self, from: data) {
            return decoded
        }
        if raw.contains("\n") {
            return raw.split(separator: "\n").map(String.init)
        }
        return raw.split(separator: ",").map(String.init)
    }

    // MARK: Regole (`selection.ts`)

    /// Clic: quella riga. ⇧ clic: da quella dell'ultimo clic a questa. ⌘ clic: aggiunge o toglie.
    nonisolated static func pick(_ rows: Set<Int>, anchor: Int, row: Int, shift: Bool, command: Bool) -> (rows: Set<Int>, anchor: Int) {
        if shift && command, anchor >= 0 {
            let range = Set(min(anchor, row)...max(anchor, row))
            return (rows.union(range), row)
        }
        if shift, anchor >= 0 { return (Set(min(anchor, row)...max(anchor, row)), anchor) }
        if command {
            var next = rows
            if next.remove(row) == nil { next.insert(row) }
            return (next, row)
        }
        return ([row], row)
    }

    /// Le voci in `at` si spostano insieme, nel loro ordine, prima di quella che stava in `to`
    /// (`list.count` = in fondo).
    nonisolated static func moveMany<T>(_ list: [T], at: [Int], to: Int) -> [T] {
        let moving = Set(at)
        let rest = list.enumerated().filter { !moving.contains($0.offset) }.map(\.element)
        let position = min(rest.count, max(0, to - at.filter { $0 < to }.count))
        return Array(rest[..<position]) + list.enumerated().filter { moving.contains($0.offset) }.map(\.element) + Array(rest[position...])
    }

    private enum Modifier { case shift, command }

    /// Un tocco di SwiftUI non dice quali tasti erano premuti: si chiede alla tastiera,
    /// ad AppKit (NSEvent), e in mancanza all'ultimo movimento del puntatore.
    private static func isDown(_ modifier: Modifier) -> Bool {
        #if targetEnvironment(macCatalyst)
        if let eventClass = NSClassFromString("NSEvent") as? NSObject.Type,
           let flags = eventClass.value(forKey: "modifierFlags") as? UInt {
            switch modifier {
            case .shift: return (flags & (1 << 17)) != 0
            case .command: return (flags & (1 << 20)) != 0
            }
        }
        #endif
        let keys = GCKeyboard.coalesced?.keyboardInput
        switch modifier {
        case .shift:
            return keys?.button(forKeyCode: .leftShift)?.isPressed == true || keys?.button(forKeyCode: .rightShift)?.isPressed == true
                || DesktopPointer.modifiers.contains(.shift)
        case .command:
            return keys?.button(forKeyCode: .leftGUI)?.isPressed == true || keys?.button(forKeyCode: .rightGUI)?.isPressed == true
                || DesktopPointer.modifiers.contains(.command)
        }
    }
}

extension View {
    /// Sul Mac una riga selezionabile si trascina: su una playlist della libreria
    /// per aggiungerla, dentro la propria playlist per riordinarla.
    @ViewBuilder
    func songDrag(_ select: SongSelect?) -> some View {
        if Platform.isDesktop, let select {
            draggable(DesktopSelection.shared.dragPayload(select)) {
                Text(DesktopSelection.shared.dragLabel)
                    .font(Typography.system(13, .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color(hex: 0x282828)))
            }
        } else {
            self
        }
    }

    /// Dove cadono i brani trascinati, quando la destinazione li accetta.
    @ViewBuilder
    func songDrop(_ isEnabled: Bool, isTargeted: @escaping (Bool) -> Void, perform: @escaping ([String]) -> Bool) -> some View {
        if Platform.isDesktop, isEnabled {
            dropDestination(for: String.self) { items, _ in
                let ids = DesktopSelection.songIds(in: items)
                return !ids.isEmpty && perform(ids)
            } isTargeted: { isTargeted($0) }
        } else {
            self
        }
    }
}

/// Il menu di più brani scelti (le voci comuni di `Selection.#items`).
struct SelectionActionSheet: View {

    let batch: DesktopSelection.Batch

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.sheetDismiss) private var dismiss
    @State private var isChoosingPlaylist = false

    private var allLiked: Bool { batch.songs.allSatisfy(library.isLiked) }

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()
            VStack(spacing: 0) {
                Text(tCount(batch.songs.count, one: "1 brano", many: "%lld brani"))
                    .font(Typography.system(14, .bold))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                ActionRow(symbol: "list.bullet", title: "Aggiungi alla coda") {
                    player.addToQueue(batch.songs)
                    toast(t("Aggiunto alla coda"))
                    dismiss()
                }
                ActionRow(symbol: "text.line.first.and.arrowtriangle.forward", title: "Riproduci dopo") {
                    player.playNext(batch.songs)
                    dismiss()
                }
                ActionRow(
                    symbol: allLiked ? "heart.fill" : "heart",
                    title: allLiked ? "Rimuovi dai brani che ti piacciono" : "Aggiungi ai brani che ti piacciono",
                    tint: allLiked ? Theme.Color.accent : Theme.Color.textPrimary
                ) {
                    let wanted = !allLiked
                    for song in batch.songs where library.isLiked(song) != wanted { library.toggleLike(song: song) }
                    dismiss()
                }
                if let remove = batch.remove {
                    ActionRow(symbol: "minus.circle", title: "Rimuovi da questa playlist") {
                        remove()
                        dismiss()
                    }
                }
                ActionRow(symbol: "plus.circle", title: "Aggiungi a una playlist") { isChoosingPlaylist = true }
                Spacer(minLength: 0)
            }
            .padding(.top, 6)
        }
        .slideUpSheet(isPresented: $isChoosingPlaylist, heightRatio: 0.8) {
            PlaylistPickerSheet(songIds: batch.songs.map(\.id))
        }
    }
}

/// Cosa sta fissato in cima alla libreria del Mac, come "Fissa playlist" di Spotify
/// (webapp `pins.svelte.ts`): gli id delle voci ("playlist-…", "album-…", "artist-…").
/// Resta sul dispositivo. I brani che ti piacciono sono sempre in cima.
@MainActor
final class PinsStore: ObservableObject {

    static let shared = PinsStore()
    private static let key = "desktop.fissati"

    @Published private(set) var keys = UserDefaults.standard.stringArray(forKey: PinsStore.key) ?? []

    func isPinned(_ key: String) -> Bool { keys.contains(key) }

    func toggle(_ key: String) {
        let on = !isPinned(key)
        keys = on ? [key] + keys : keys.filter { $0 != key }
        UserDefaults.standard.set(keys, forKey: Self.key)
        toast(t(on ? "Fissato in cima alla libreria" : "Non è più fissato"))
    }
}

#if targetEnvironment(macCatalyst)
private weak var currentFirstResponderTarget: UIResponder?

extension UIResponder {
    static var activeTextInput: Bool {
        currentFirstResponderTarget = nil
        UIApplication.shared.sendAction(#selector(findActiveResponder(_:)), to: nil, from: nil, for: nil)
        return currentFirstResponderTarget is UITextInput
    }

    @objc private func findActiveResponder(_ sender: Any) {
        currentFirstResponderTarget = self
    }
}

/// I tasti senza modificatori che valgono per la selezione (webapp `selection.svelte.ts`):
/// stanno in fondo alla catena dei risponditori, così un campo di testo, un menu aperto o
/// la vista allargata li prendono prima. ⌘A arriva dalla voce "Seleziona tutto" di sistema.
final class DesktopKeys: UIResponder, UIApplicationDelegate {

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(clearSelection)),
            UIKeyCommand(input: "\u{8}", modifierFlags: [], action: #selector(removeSelected)),
            UIKeyCommand(input: UIKeyCommand.inputDelete, modifierFlags: [], action: #selector(removeSelected))
        ]
    }

    @objc private func clearSelection() { DesktopSelection.shared.clear() }
    @objc private func removeSelected() { DesktopSelection.shared.removeSelected() }

    override func selectAll(_ sender: Any?) { DesktopSelection.shared.selectAll() }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if UIResponder.activeTextInput { return false }
        if action == #selector(selectAll(_:)) { return DesktopSelection.shared.list != nil }
        if action == #selector(clearSelection) || action == #selector(removeSelected) { return !DesktopSelection.shared.rows.isEmpty }
        return super.canPerformAction(action, withSender: sender)
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        builder.remove(menu: .find)
    }
}
#endif
