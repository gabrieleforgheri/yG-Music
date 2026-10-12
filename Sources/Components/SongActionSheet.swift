import SwiftUI

/// Menu contestuale di un brano, aperto dai tre puntini.
/// Riproduce l'ordine di voci del menu originale, meno quelle senza corrispondenza
/// in una libreria personale (condivisione social, code collaborative).
struct SongActionSheet: View {

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigator: Navigator
    @Environment(\.sheetDismiss) private var dismiss

    let song: Song
    /// Vero quando il menu è aperto dalla riproduzione a schermo intero:
    /// per mostrare la pagina di destinazione va chiusa anche quella.
    var opensOverNowPlaying: Bool = false
    /// L'album o la playlist da cui è aperto il menu: lì il brano si può nascondere.
    var list: (id: String, title: String)? = nil
    /// Dalla pagina di una playlist propria: toglie il brano da lì.
    var onRemoveFromPlaylist: (() -> Void)? = nil
    @ObservedObject private var hidden = HiddenStore.shared

    @State private var isChoosingPlaylist = false
    @State private var isShowingStreamInfo = false
    @State private var isShowingCredits = false

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    header

                    Divider()
                        .overlay(Theme.Color.divider)
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.bottom, 8)

                    ActionRow(
                        symbol: library.isLiked(song) ? "heart.fill" : "heart",
                        title: library.isLiked(song)
                            ? "Rimuovi dai brani che ti piacciono"
                            : "Aggiungi ai brani che ti piacciono",
                        tint: library.isLiked(song) ? Theme.Color.accent : Theme.Color.textPrimary
                    ) {
                        library.toggleLike(song: song)
                    }

                    ActionRow(symbol: "plus.circle", title: "Aggiungi a una playlist") {
                        isChoosingPlaylist = true
                    }

                    if let onRemoveFromPlaylist {
                        ActionRow(symbol: "minus.circle", title: "Rimuovi da questa playlist") {
                            onRemoveFromPlaylist()
                            dismiss()
                        }
                    }

                    ActionRow(symbol: "text.line.first.and.arrowtriangle.forward", title: "Riproduci dopo") {
                        player.playNext([song])
                        dismiss()
                    }

                    ActionRow(symbol: "list.bullet", title: "Aggiungi alla coda") {
                        player.addToQueue([song])
                        dismiss()
                    }

                    ActionRow(symbol: "dot.radiowaves.left.and.right", title: "Vai alla radio del brano") {
                        // su Ruscello la radio è una pagina (`mx-radio-`), come su Spotify
                        if session.isRuscello {
                            open(YGLink.radio(seed: song.id, name: song.title, coverArt: song.coverArt))
                        } else {
                            startRadio()
                        }
                    }

                    // Queste voci portano alla pagina vera, a schermo intero:
                    // il menu si chiude e la destinazione viene aperta dalla
                    // struttura principale, non dentro il foglio.
                    if let artistId = song.artistId, let artist = song.artist, !artistId.isEmpty {
                        ActionRow(symbol: "person", title: "Vai all'artista") {
                            open(.artist(id: artistId, name: artist))
                        }
                    }

                    if let albumId = song.albumId, let album = song.album, !albumId.isEmpty {
                        ActionRow(symbol: "square.stack", title: "Vai all'album") {
                            open(.album(id: albumId, title: album))
                        }
                    }

                    if session.isRuscello {
                        if let list {
                            let off = hidden.isHidden(in: list.id, songId: song.id)
                            ActionRow(symbol: off ? "plus.circle" : "minus.circle", title: off ? "Mostra il brano" : "Nascondi il brano") {
                                hidden.toggleHidden(in: list, song: song)
                                dismiss()
                            }
                        }
                        ActionRow(
                            symbol: "clock",
                            title: hidden.isSnoozed(song.id) ? t("Annulla il posticipo") : t("Posticipa per %lld giorni", hidden.snoozeDays)
                        ) {
                            hidden.toggleSnooze(song)
                            dismiss()
                        }
                        ActionRow(
                            symbol: "minus.circle",
                            title: hidden.isTasteExcluded(song.id) ? "Includi nel profilo dei gusti" : "Escludi dal profilo dei gusti"
                        ) {
                            hidden.toggleTaste(song)
                            dismiss()
                        }
                        ActionRow(symbol: "music.note.list", title: "Mostra i crediti") {
                            isShowingCredits = true
                        }
                        ShareRow(url: YGLink.song(song, base: session.client?.server.baseURL), title: song.title)
                    }

                    ActionRow(symbol: "waveform", title: "Informazioni sul flusso") {
                        isShowingStreamInfo = true
                    }
                }
                .padding(.top, 6)
                .padding(.bottom, 32)
            }
        }
        .slideUpSheet(isPresented: $isChoosingPlaylist, heightRatio: 0.8) {
            PlaylistPickerSheet(songIds: [song.id])
        }
        .slideUpSheet(isPresented: $isShowingStreamInfo, heightRatio: 0.55) {
            StreamInfoSheet(song: song)
        }
        .slideUpSheet(isPresented: $isShowingCredits, heightRatio: 0.7) {
            CreditsSheet(song: song)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Artwork(coverArt: song.coverArt, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(Typography.system(16, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(2)
                if let artist = song.artist {
                    Text(artist)
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 16)
    }

    private func open(_ route: Route) {
        dismiss()
        navigator.open(route, closingNowPlaying: opensOverNowPlaying)
    }

    /// Coda costruita sui brani sonicamente simili a questo.
    private func startRadio() {
        guard let client = session.client else { return }
        dismiss()
        Task {
            let similar = (try? await client.similarSongs(to: song.id, limit: 50)) ?? []
            await MainActor.run {
                player.play(
                    songs: [song] + similar.filter { $0.id != song.id },
                    startAt: 0,
                    context: PlaybackContext(kind: .radio, title: t("Radio di %@", song.title), id: song.id)
                )
            }
        }
    }
}

/// Riga del menu contestuale: icona a sinistra, testo accanto.
struct ActionRow: View {

    let symbol: String
    let title: String
    var tint: Color = Theme.Color.textPrimary
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ActionRowLabel(symbol: symbol, title: title, tint: tint)
        }
        .buttonStyle(.hand)
    }
}

struct ActionRowLabel: View {

    let symbol: String
    let title: String
    var tint: Color = Theme.Color.textPrimary

    @State private var isHovered = false

    var body: some View {
        // sul Mac le voci sono quelle fitte di un menu contestuale, e si evidenziano al passaggio
        HStack(spacing: Platform.isDesktop ? 12 : 16) {
            Image(systemName: symbol)
                .font(Typography.system(Platform.isDesktop ? 15 : 19))
                .frame(width: Platform.isDesktop ? 20 : 24)
            Text(t(title))
                .font(Platform.isDesktop ? Typography.system(14) : Typography.rowTitle)
            Spacer(minLength: 0)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, Platform.isDesktop ? 12 : Theme.Metric.screenPadding)
        .frame(height: Platform.isDesktop ? 40 : 52)
        .background(RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(isHovered ? 0.1 : 0)).padding(.horizontal, 4))
        .contentShape(Rectangle())
        .onHover { isHovered = Platform.isDesktop && $0 }
    }
}

/// Elenco delle playlist a cui aggiungere i brani scelti, più la voce per
/// crearne una nuova. Il segno di spunta conferma l'aggiunta.
struct PlaylistPickerSheet: View {

    @EnvironmentObject private var library: LibraryStore
    @Environment(\.sheetDismiss) private var dismiss

    let songIds: [String]
    @EnvironmentObject private var session: AppSession
    /// Brani già nella playlist scelta: si chiede prima, come Spotify.
    @State private var duplicate: (playlist: Playlist, fresh: [String])?

    /// Solo le playlist proprie si possono riempire (non quelle di Deezer o di altri).
    private var ownPlaylists: [Playlist] {
        guard session.isRuscello else { return library.playlists }
        let me = session.me?.username ?? session.username
        return library.playlists.filter { !$0.id.hasPrefix("dp-") && ($0.owner == nil || $0.owner == me) }
    }

    @State private var isCreating = false
    @State private var newName = ""
    /// Playlist a cui i brani sono già stati aggiunti da questa schermata.
    @State private var added: Set<String> = []

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Aggiungi a una playlist")
                        .font(Typography.system(20, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                    Spacer(minLength: 8)
                    Button("Nuova playlist") { isCreating = true }
                        .font(Typography.system(15, .bold))
                        .foregroundStyle(Theme.Color.accent)
                }
                .padding(.horizontal, Theme.Metric.screenPadding)
                .padding(.top, 12)
                .padding(.bottom, 14)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(ownPlaylists) { playlist in
                            Button {
                                Task { await check(playlist) }
                            } label: {
                                HStack(spacing: 12) {
                                    Artwork(
                                        coverArt: playlist.coverArt,
                                        size: Theme.Metric.rowArtwork,
                                        placeholderSymbol: "music.note.list"
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(playlist.name)
                                            .font(Typography.rowTitle)
                                            .foregroundStyle(Theme.Color.textPrimary)
                                            .lineLimit(1)
                                        Text(tCount(playlist.songCount ?? 0, one: "1 brano", many: "%lld brani"))
                                            .font(Typography.subtitle)
                                            .foregroundStyle(Theme.Color.textSecondary)
                                    }
                                    Spacer(minLength: 8)

                                    Image(systemName: added.contains(playlist.id) ? "checkmark.circle.fill" : "plus.circle")
                                        .font(Typography.system(22))
                                        .foregroundStyle(added.contains(playlist.id) ? Theme.Color.accent : Theme.Color.textSecondary)
                                        .contentTransition(.symbolEffect(.replace.offUp))
                                }
                                .padding(.horizontal, Theme.Metric.screenPadding)
                                .padding(.vertical, Theme.Metric.rowVerticalPadding)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.hand)
                        }

                        if ownPlaylists.isEmpty {
                            EmptyStateView(
                                symbol: "music.note.list",
                                title: "Nessuna playlist",
                                message: "Creane una per iniziare a raccogliere i tuoi brani."
                            )
                            .padding(.top, 40)
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .appAlert("Già aggiunto", isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } })) {
            if let duplicate {
                let some = !duplicate.fresh.isEmpty
                Button(t(some ? "Aggiungi tutti" : "Aggiungi comunque")) { add(songIds, to: duplicate.playlist) }
                Button(t(some ? "Aggiungi solo i nuovi" : "Non aggiungere"), role: .cancel) {
                    if some { add(duplicate.fresh, to: duplicate.playlist) }
                }
            }
        } message: {
            if let duplicate {
                Text(songIds.count == 1
                    ? t("Questo brano è già nella playlist %@.", duplicate.playlist.name)
                    : duplicate.fresh.isEmpty
                        ? t("Questi brani sono già nella playlist %@.", duplicate.playlist.name)
                        : t("Alcuni brani sono già nella playlist %@.", duplicate.playlist.name))
            }
        }
        .appAlert("Nuova playlist", isPresented: $isCreating) {
            TextField("Nome della playlist", text: $newName)
            Button("Annulla", role: .cancel) { newName = "" }
            Button("Crea") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                newName = ""
                guard !name.isEmpty else { return }
                Haptics.check()
                Task {
                    await library.createPlaylist(named: name, songIds: songIds)
                    dismiss()
                }
            }
        }
    }

    /// Se qualche brano è già nella playlist si chiede prima: uno solo "Aggiungi comunque /
    /// Non aggiungere", più d'uno "Aggiungi tutti / Aggiungi solo i nuovi".
    private func check(_ playlist: Playlist) async {
        guard !added.contains(playlist.id) else { return }
        let have = Set(((try? await session.client?.playlist(id: playlist.id))?.tracks ?? []).map(\.id))
        let fresh = songIds.filter { !have.contains($0) }
        if fresh.count == songIds.count { add(songIds, to: playlist) } else { duplicate = (playlist, fresh) }
    }

    private func add(_ songIds: [String], to playlist: Playlist) {
        guard !added.contains(playlist.id) else { return }
        Haptics.check()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) {
            _ = added.insert(playlist.id)
        }
        Task {
            await library.addSongs(songIds, toPlaylist: playlist.id)
            // Un attimo perché la spunta si veda, poi la tendina si chiude.
            try? await Task.sleep(for: .milliseconds(450))
            dismiss()
        }
    }
}
