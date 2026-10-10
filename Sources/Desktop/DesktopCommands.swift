import SwiftUI

/// La barra dei menu del Mac con le scorciatoie di Spotify desktop (webapp
/// `shortcuts.ts`). Le scorciatoie stanno scritte accanto alle voci, quindi qui
/// non c'è il foglio ⌘/ della webapp. I tasti multimediali passano già da
/// `MPRemoteCommandCenter`, come sul telefono.
struct DesktopCommands: Commands {

    let session: AppSession
    let player: PlayerEngine
    let library: LibraryStore

    private var layout: DesktopLayout { .shared }

    var body: some Commands {
        // una finestra sola
        CommandGroup(replacing: .newItem) {}

        CommandGroup(replacing: .appSettings) {
            Button(t("Impostazioni e privacy")) { layout.open(.settings) }
                .keyboardShortcut(",", modifiers: .command)
        }

        CommandGroup(after: .textEditing) {
            Button(t("Cerca in questa pagina")) { layout.findInPage += 1 }
                .keyboardShortcut("f", modifiers: .command)
        }

        CommandMenu(t("Riproduzione")) {
            Button(t("Riproduci / metti in pausa")) { player.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
            Button(t("Brano successivo")) { player.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button(t("Brano precedente")) { player.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button(t("Avanti di 5 secondi")) { player.seek(to: player.elapsed + 5) }
                .keyboardShortcut(.rightArrow, modifiers: .shift)
            Button(t("Indietro di 5 secondi")) { player.seek(to: max(0, player.elapsed - 5)) }
                .keyboardShortcut(.leftArrow, modifiers: .shift)
            Divider()
            Button(t("Riproduzione casuale")) { player.toggleShuffle() }
                .keyboardShortcut("s", modifiers: .option)
            Button(t("Ripeti")) { player.cycleRepeatMode() }
                .keyboardShortcut("r", modifiers: .option)
            Divider()
            Button(t("Alza il volume")) { player.volume = min(1, player.volume + 0.1) }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button(t("Abbassa il volume")) { player.volume = max(0, player.volume - 0.1) }
                .keyboardShortcut(.downArrow, modifiers: .command)
            Button(t("Disattiva / riattiva l’audio")) { layout.toggleMute(player) }
                .keyboardShortcut("m", modifiers: [])
            Divider()
            Button(t("Mi piace / non mi piace più")) {
                if let song = player.currentSong { library.toggleLike(song: song) }
            }
            .keyboardShortcut("b", modifiers: [.option, .shift])
        }

        CommandMenu(t("Vai")) {
            Button(t("Apri la ricerca")) { layout.focusSearch += 1 }
                .keyboardShortcut("k", modifiers: .command)
            Button(t("Vai a Cerca")) { layout.showSearch() }
                .keyboardShortcut("l", modifiers: [.control, .shift])
            Button(t("Vai alla Home")) { layout.home() }
                .keyboardShortcut("h", modifiers: [.option, .shift])
            Divider()
            Button(t("Vai a La tua libreria")) { showLibrary(.all) }
                .keyboardShortcut("0", modifiers: [.option, .shift])
            Button(t("Vai alle playlist")) { showLibrary(.playlists) }
                .keyboardShortcut("1", modifiers: [.option, .shift])
            Button(t("Vai agli artisti")) { showLibrary(.artists) }
                .keyboardShortcut("3", modifiers: [.option, .shift])
            Button(t("Vai agli album")) { showLibrary(.albums) }
                .keyboardShortcut("4", modifiers: [.option, .shift])
            Button(t("Vai ai brani che ti piacciono")) { layout.open(.likedSongs) }
                .keyboardShortcut("s", modifiers: [.option, .shift])
            Divider()
            Button(t("Vai alla coda")) { layout.panel = .queue }
                .keyboardShortcut("q", modifiers: [.option, .shift])
            Button(t("Vai a In riproduzione")) { if player.hasActiveTrack { layout.panel = .now } }
                .keyboardShortcut("j", modifiers: [.option, .shift])
            Button(t("Mostra / nascondi In riproduzione")) { layout.toggle(.now) }
                .keyboardShortcut("r", modifiers: [.option, .shift])
            Button(t("Mostra / riduci La tua libreria")) {
                layout.libWidth = layout.isCompact ? 300 : DesktopLayout.libIcons
            }
            .keyboardShortcut("l", modifiers: [.option, .shift])
            Divider()
            Button(t("Esci")) { session.signOut() }
                .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(0xF709)!)), modifiers: [.option, .shift])
        }
    }

    private func showLibrary(_ filter: LibraryView.LibraryFilter) {
        layout.libraryFilter = filter.rawValue
        if layout.isCompact { layout.libWidth = 300 }
    }
}
