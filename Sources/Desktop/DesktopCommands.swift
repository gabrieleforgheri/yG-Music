import SwiftUI

/// Una scorciatoia da tastiera del Mac: la stessa tabella fa la barra dei menu
/// e il foglio ⌘/ (webapp `shortcuts.ts`, le scorciatoie di Spotify desktop).
struct DesktopShortcut: Identifiable {

    struct Context {
        let session: AppSession
        let player: PlayerEngine
        let library: LibraryStore
    }

    let id = UUID()
    let title: String
    let key: KeyEquivalent
    var modifiers: EventModifiers = []
    /// Come si scrive il tasto nel foglio (lo spazio e le frecce non hanno una lettera).
    let keyName: String
    let run: @MainActor (Context) -> Void

    /// I tasti in fila, come li scrive il Mac.
    var keys: [String] {
        var out: [String] = []
        if modifiers.contains(.control) { out.append("⌃") }
        if modifiers.contains(.option) { out.append("⌥") }
        if modifiers.contains(.shift) { out.append("⇧") }
        if modifiers.contains(.command) { out.append("⌘") }
        return out + [keyName]
    }

    @MainActor private static var layout: DesktopLayout { .shared }

    private static func showLibrary(_ filter: LibraryView.LibraryFilter) -> @MainActor (Context) -> Void {
        { _ in
            layout.libraryFilter = filter.rawValue
            if layout.isCompact { layout.libWidth = 300 }
        }
    }

    static let groups: [(title: String, rows: [DesktopShortcut])] = [
        ("Riproduzione", [
            DesktopShortcut(title: "Riproduci / metti in pausa", key: .space, keyName: "Spazio") { $0.player.togglePlayPause() },
            DesktopShortcut(title: "Brano successivo", key: .rightArrow, modifiers: .command, keyName: "→") { $0.player.next() },
            DesktopShortcut(title: "Brano precedente", key: .leftArrow, modifiers: .command, keyName: "←") { $0.player.previous() },
            DesktopShortcut(title: "Avanti di 5 secondi", key: .rightArrow, modifiers: .shift, keyName: "→") { $0.player.seek(to: $0.player.elapsed + 5) },
            DesktopShortcut(title: "Indietro di 5 secondi", key: .leftArrow, modifiers: .shift, keyName: "←") { $0.player.seek(to: max(0, $0.player.elapsed - 5)) },
            DesktopShortcut(title: "Riproduzione casuale", key: "s", modifiers: .option, keyName: "S") { $0.player.toggleShuffle() },
            DesktopShortcut(title: "Ripeti", key: "r", modifiers: .option, keyName: "R") { $0.player.cycleRepeatMode() },
            DesktopShortcut(title: "Alza il volume", key: .upArrow, modifiers: .command, keyName: "↑") { $0.player.volume = min(1, $0.player.volume + 0.1) },
            DesktopShortcut(title: "Abbassa il volume", key: .downArrow, modifiers: .command, keyName: "↓") { $0.player.volume = max(0, $0.player.volume - 0.1) },
            DesktopShortcut(title: "Disattiva / riattiva l’audio", key: "m", keyName: "M") { layout.toggleMute($0.player) },
            DesktopShortcut(title: "Mi piace / non mi piace più", key: "b", modifiers: [.option, .shift], keyName: "B") {
                if let song = $0.player.currentSong { $0.library.toggleLike(song: song) }
            }
        ]),
        ("Navigazione", [
            DesktopShortcut(title: "Apri la ricerca", key: "k", modifiers: .command, keyName: "K") { _ in layout.focusSearch += 1 },
            DesktopShortcut(title: "Vai a Cerca", key: "l", modifiers: [.control, .shift], keyName: "L") { _ in layout.showSearch() },
            DesktopShortcut(title: "Vai alla Home", key: "h", modifiers: [.option, .shift], keyName: "H") { _ in layout.home() },
            DesktopShortcut(title: "Vai a La tua libreria", key: "0", modifiers: [.option, .shift], keyName: "0", run: showLibrary(.all)),
            DesktopShortcut(title: "Vai alle playlist", key: "1", modifiers: [.option, .shift], keyName: "1", run: showLibrary(.playlists)),
            DesktopShortcut(title: "Vai agli artisti", key: "3", modifiers: [.option, .shift], keyName: "3", run: showLibrary(.artists)),
            DesktopShortcut(title: "Vai agli album", key: "4", modifiers: [.option, .shift], keyName: "4", run: showLibrary(.albums)),
            DesktopShortcut(title: "Vai ai brani che ti piacciono", key: "s", modifiers: [.option, .shift], keyName: "S") { _ in layout.open(.likedSongs) },
            DesktopShortcut(title: "Vai alla coda", key: "q", modifiers: [.option, .shift], keyName: "Q") { _ in layout.panel = .queue },
            DesktopShortcut(title: "Vai a In riproduzione", key: "j", modifiers: [.option, .shift], keyName: "J") {
                if $0.player.hasActiveTrack { layout.panel = .now }
            },
            DesktopShortcut(title: "Vai alle impostazioni", key: ",", modifiers: .command, keyName: ",") { _ in layout.open(.settings) },
            DesktopShortcut(title: "Mostra / nascondi In riproduzione", key: "r", modifiers: [.option, .shift], keyName: "R") { _ in layout.toggle(.now) },
            DesktopShortcut(title: "Mostra / riduci La tua libreria", key: "l", modifiers: [.option, .shift], keyName: "L") { _ in
                layout.libWidth = layout.isCompact ? 300 : DesktopLayout.libIcons
            }
        ]),
        ("Altro", [
            DesktopShortcut(title: "Cerca in questa pagina", key: "f", modifiers: .command, keyName: "F") { _ in layout.findInPage += 1 },
            DesktopShortcut(title: "Apri il menu contestuale", key: "j", modifiers: .option, keyName: "J") { _ in DesktopSelection.shared.openMenu() },
            DesktopShortcut(title: "Scorciatoie da tastiera", key: "/", modifiers: .command, keyName: "/") { _ in layout.showsShortcuts.toggle() },
            DesktopShortcut(title: "Esci", key: KeyEquivalent(Character(UnicodeScalar(0xF709)!)), modifiers: [.option, .shift], keyName: "F6") { $0.session.signOut() }
        ])
    ]

    /// Quelle che non stanno nella tabella perché le dà il sistema o la catena dei tasti.
    static let extra: [(keys: [String], title: String)] = [
        (["⌘", "A"], "Seleziona tutti i brani"),
        (["⌫"], "Rimuovi da questa playlist"),
        (["Esc"], "Annulla la selezione")
    ]
}

/// La barra dei menu del Mac. I tasti multimediali passano già da
/// `MPRemoteCommandCenter`, come sul telefono.
struct DesktopCommands: Commands {

    let session: AppSession
    let player: PlayerEngine
    let library: LibraryStore

    var body: some Commands {
        // una finestra sola, e le impostazioni stanno nel menu Vai
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .appSettings) {}

        CommandMenu(t("Riproduzione")) { items(DesktopShortcut.groups[0].rows) }
        CommandMenu(t("Vai")) { items(DesktopShortcut.groups[1].rows) }
        CommandGroup(after: .textEditing) { items(DesktopShortcut.groups[2].rows) }
    }

    private func items(_ rows: [DesktopShortcut]) -> some View {
        ForEach(rows) { row in
            Button(t(row.title)) { row.run(.init(session: session, player: player, library: library)) }
                .keyboardShortcut(row.key, modifiers: row.modifiers)
        }
    }
}

/// Il foglio ⌘/ con tutte le scorciatoie (webapp `ShortcutsSheet.svelte`).
struct DesktopShortcutsSheet: View {

    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea().onTapGesture(perform: close)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Scorciatoie da tastiera")
                        .font(Typography.system(22, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                    Spacer()
                    DesktopBarButton(symbol: "xmark", help: "Chiudi", action: close)
                }
                .padding(.bottom, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(DesktopShortcut.groups, id: \.title) { group in
                            Text(t(group.title))
                                .font(Typography.system(14, .bold))
                                .foregroundStyle(Theme.Color.textPrimary)
                                .padding(.top, 14)
                                .padding(.bottom, 4)
                            ForEach(group.rows) { line(t($0.title), $0.keys) }
                            if group.title == "Altro" {
                                ForEach(DesktopShortcut.extra, id: \.title) { line(t($0.title), $0.keys) }
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 560, maxHeight: 620)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: 0x282828)))
            .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
            .padding(24)
        }
        // Esc: `onExitCommand` su Catalyst non c'è
        .background(Button("", action: close).keyboardShortcut(.cancelAction).opacity(0))
    }

    private func line(_ title: String, _ keys: [String]) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(Typography.system(14))
                .foregroundStyle(Theme.Color.textSecondary)
            Spacer(minLength: 12)
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(t(key))
                    .font(Typography.system(12, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 26, minHeight: 24)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.1)))
            }
        }
        .frame(height: 32)
    }
}
