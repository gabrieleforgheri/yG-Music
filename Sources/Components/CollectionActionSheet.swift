import SwiftUI

/// Elemento su cui è stata tenuta premuta la copertina.
enum CollectionTarget: Identifiable, Equatable {
    case album(Album)
    case playlist(Playlist)
    case artist(Artist)
    /// Un mix di yG Music (`mx-…`), solo con Ruscello.
    case mix(RuscelloMix)

    var id: String {
        switch self {
        case .album(let album): return "album-\(album.id)"
        case .playlist(let playlist): return "playlist-\(playlist.id)"
        case .artist(let artist): return "artist-\(artist.id)"
        case .mix(let mix): return "mix-\(mix.id)"
        }
    }
}

/// Menu che compare tenendo premuta una copertina in Home o in libreria.
///
/// Le voci sono quelle che il server può davvero eseguire: niente condivisione,
/// ascolto di gruppo o cartelle, che un server Subsonic non offre.
struct CollectionActionSheet: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var navigator: Navigator
    @Environment(\.sheetDismiss) private var dismiss

    let target: CollectionTarget

    @State private var isChoosingPlaylist = false
    @State private var isConfirmingDelete = false
    @State private var tracks: [Song] = []
    @State private var isNamingCopy = false
    @State private var copyName = ""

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

                    if Platform.isDesktop, let pinTitle {
                        let pinned = pins.isPinned(target.id)
                        ActionRow(
                            symbol: pinned ? "pin.fill" : "pin",
                            title: pinned ? "Togli dai fissati" : pinTitle,
                            tint: pinned ? Theme.Color.accent : Theme.Color.textPrimary
                        ) {
                            pins.toggle(target.id)
                            dismiss()
                        }
                    }

                    switch target {
                    case .album(let album): albumRows(album)
                    case .playlist(let playlist): playlistRows(playlist)
                    case .artist(let artist): artistRows(artist)
                    case .mix(let mix): mixRows(mix)
                    }
                }
                .padding(.top, 6)
                .padding(.bottom, 32)
            }
        }
        .task { await loadTracks() }
        .slideUpSheet(isPresented: $isChoosingPlaylist, heightRatio: 0.8) {
            PlaylistPickerSheet(songIds: tracks.map(\.id))
        }
        .appAlert("Copia come playlist", isPresented: $isNamingCopy) {
            TextField("Nome", text: $copyName)
            Button("Annulla", role: .cancel) {}
            Button("OK") {
                let name = copyName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                Task {
                    if await library.createPlaylist(named: name, songIds: tracks.map(\.id)) != nil {
                        toast(t("Playlist creata"))
                    }
                    dismiss()
                }
            }
        }
        .appAlert("Eliminare la playlist?", isPresented: $isConfirmingDelete) {
            Button("Annulla", role: .cancel) {}
            Button("Elimina", role: .destructive) {
                guard case .playlist(let playlist) = target else { return }
                Task {
                    await library.deletePlaylist(playlist.id)
                    dismiss()
                }
            }
        } message: {
            Text("L'operazione non si può annullare.")
        }
    }

    @ObservedObject private var pins = PinsStore.shared

    /// "Fissa…" per quello che sta nella libreria; i mix no.
    private var pinTitle: String? {
        switch target {
        case .album: return "Fissa album"
        case .playlist: return "Fissa playlist"
        case .artist: return "Fissa artista"
        case .mix: return nil
        }
    }

    // MARK: Intestazione

    private var header: some View {
        HStack(spacing: 12) {
            Group {
                if case .artist(let artist) = target {
                    ArtistAvatar(artistId: artist.id, size: 52)
                } else if case .mix(let mix) = target {
                    MixArtwork(mix: mix.asMix, size: 52)
                } else {
                    Artwork(coverArt: coverArt, size: 52, placeholderSymbol: placeholderSymbol)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.system(16, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(2)
                Text(t(subtitle))
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 16)
    }

    private var coverArt: String? {
        switch target {
        case .album(let album): return album.coverArt
        case .playlist(let playlist): return playlist.coverArt
        case .artist(let artist): return artist.coverArt
        case .mix(let mix): return mix.coverArt
        }
    }

    private var placeholderSymbol: String {
        switch target {
        case .album: return "music.note"
        case .playlist, .mix: return "music.note.list"
        case .artist: return "person.fill"
        }
    }

    private var title: String {
        switch target {
        case .album(let album): return album.name
        case .playlist(let playlist): return playlist.name
        case .artist(let artist): return artist.name
        case .mix(let mix): return mix.title
        }
    }

    private var subtitle: String {
        switch target {
        case .album(let album): return album.artist ?? "Album"
        case .playlist(let playlist): return playlist.owner ?? "Playlist"
        case .artist: return "Artista"
        case .mix: return "yG Music"
        }
    }

    // MARK: Voci

    @ViewBuilder
    private func albumRows(_ album: Album) -> some View {
        ActionRow(symbol: "play.circle", title: "Riproduci") {
            play(context: PlaybackContext(kind: .album, title: album.name, id: album.id))
        }

        ActionRow(symbol: "shuffle", title: "Riproduci in ordine casuale") {
            playShuffled(context: PlaybackContext(kind: .album, title: album.name, id: album.id))
        }

        ActionRow(
            symbol: library.isSaved(album) ? "checkmark.circle.fill" : "plus.circle",
            title: library.isSaved(album) ? "Rimuovi dalla libreria" : "Salva nella libreria",
            tint: library.isSaved(album) ? Theme.Color.accent : Theme.Color.textPrimary
        ) {
            library.toggleSave(album: album)
            dismiss()
        }

        downloadRow(
            id: album.id,
            record: DownloadedCollection(
                id: album.id,
                kind: .album,
                title: album.name,
                subtitle: album.artist ?? "",
                coverArt: album.coverArt,
                songIds: tracks.map(\.id)
            )
        )

        ActionRow(symbol: "plus.circle", title: "Aggiungi a una playlist") {
            isChoosingPlaylist = true
        }

        ActionRow(symbol: "list.bullet", title: "Aggiungi alla coda") {
            player.addToQueue(tracks)
            dismiss()
        }

        if let artistId = album.artistId, let artist = album.artist, !artistId.isEmpty {
            ActionRow(symbol: "person", title: "Vai all'artista") {
                open(.artist(id: artistId, name: artist))
            }
        }

        if session.isRuscello {
            ShareRow(url: YGLink.album(album.id, base: session.client?.server.baseURL), title: album.name)
        }
    }

    @ViewBuilder
    private func playlistRows(_ playlist: Playlist) -> some View {
        ActionRow(symbol: "play.circle", title: "Riproduci") {
            play(context: PlaybackContext(kind: .playlist, title: playlist.name, id: playlist.id))
        }

        ActionRow(symbol: "shuffle", title: "Riproduci in ordine casuale") {
            playShuffled(context: PlaybackContext(kind: .playlist, title: playlist.name, id: playlist.id))
        }

        downloadRow(
            id: playlist.id,
            record: DownloadedCollection(
                id: playlist.id,
                kind: .playlist,
                title: playlist.name,
                subtitle: playlist.owner ?? "",
                coverArt: playlist.coverArt ?? tracks.first?.coverArt,
                songIds: tracks.map(\.id)
            )
        )

        ActionRow(symbol: "list.bullet", title: "Aggiungi alla coda") {
            player.addToQueue(tracks)
            dismiss()
        }

        // solo le proprie si modificano; su Ruscello lo dice l'id e chi l'ha fatta
        let me = session.me?.username ?? session.username
        let own = !session.isRuscello || (!playlist.id.hasPrefix("dp-") && (playlist.owner == nil || playlist.owner == me))
        if own {
            ActionRow(symbol: "pencil", title: "Nome e dettagli") {
                open(.playlist(id: playlist.id, name: playlist.name))
            }

            ActionRow(symbol: "trash", title: "Elimina playlist") {
                isConfirmingDelete = true
            }
        }

        if session.isRuscello {
            if own {
                let excluded = HiddenStore.shared.isPlaylistTasteExcluded(playlist.id)
                ActionRow(symbol: "minus.circle", title: excluded ? "Includi nel profilo dei gusti" : "Escludi dal profilo dei gusti") {
                    HiddenStore.shared.togglePlaylistTaste(playlist.id, name: playlist.name)
                    dismiss()
                }
            }
            ShareRow(url: YGLink.playlist(playlist, base: session.client?.server.baseURL), title: playlist.name)
        }
    }

    @ViewBuilder
    private func artistRows(_ artist: Artist) -> some View {
        ActionRow(
            symbol: library.isFollowed(artist) ? "person.badge.minus" : "person.badge.plus",
            title: library.isFollowed(artist) ? "Smetti di seguire" : "Segui",
            tint: library.isFollowed(artist) ? Theme.Color.accent : Theme.Color.textPrimary
        ) {
            library.toggleFollow(artist: artist)
            dismiss()
        }

        ActionRow(symbol: "dot.radiowaves.left.and.right", title: "Vai alla radio dell'artista") {
            if session.isRuscello {
                open(YGLink.radio(seed: artist.id, name: artist.name, coverArt: artist.coverArt))
            } else {
                startArtistRadio(artist)
            }
        }

        ActionRow(symbol: "list.bullet", title: "Aggiungi i popolari alla coda") {
            player.addToQueue(tracks)
            dismiss()
        }

        ActionRow(symbol: "person", title: "Vai all'artista") {
            open(.artist(id: artist.id, name: artist.name))
        }

        if session.isRuscello {
            ShareRow(url: YGLink.artist(artist.id, base: session.client?.server.baseURL), title: artist.name)
        }
    }

    /// Un mix si salva nella libreria o si copia in una playlist vera; non si scarica.
    @ViewBuilder
    private func mixRows(_ mix: RuscelloMix) -> some View {
        let saved = library.isSaved(mix: mix.id)
        ActionRow(
            symbol: saved ? "checkmark.circle.fill" : "plus.circle",
            title: saved ? "Rimuovi dalla libreria" : "Aggiungi alla libreria",
            tint: saved ? Theme.Color.accent : Theme.Color.textPrimary
        ) {
            library.toggleSave(mix: mix)
            dismiss()
        }

        ActionRow(symbol: "doc.on.doc", title: "Copia come playlist") {
            copyName = mix.title
            isNamingCopy = true
        }
        .disabled(tracks.isEmpty)

        ActionRow(symbol: "plus.circle", title: "Aggiungi a una playlist") {
            isChoosingPlaylist = true
        }
        .disabled(tracks.isEmpty)

        ActionRow(symbol: "text.line.first.and.arrowtriangle.forward", title: "Riproduci dopo") {
            player.playNext(tracks)
            toast(t("Riproduci dopo"))
            dismiss()
        }

        ActionRow(symbol: "list.bullet", title: "Aggiungi alla coda") {
            player.addToQueue(tracks)
            toast(t("Aggiunto alla coda"))
            dismiss()
        }
    }

    /// Riga di scaricamento, con lo stato aggiornato della raccolta.
    @ViewBuilder
    private func downloadRow(id: String, record: DownloadedCollection) -> some View {
        let state = downloads.state(forCollection: id)
        ActionRow(
            symbol: state == .completed ? "arrow.down.circle.fill" : "arrow.down.circle",
            title: state == .completed ? "Rimuovi il download" : state == .partial ? "Riprendi download" : state.isActive ? "Annulla download" : "Scarica",
            tint: state == .completed ? Theme.Color.accent : Theme.Color.textPrimary
        ) {
            downloads.toggle(record, songs: tracks)
            dismiss()
        }
        .disabled(tracks.isEmpty)
        .opacity(tracks.isEmpty ? 0.45 : 1)
    }

    // MARK: Azioni

    private func play(context: PlaybackContext) {
        guard !tracks.isEmpty else { return }
        player.play(songs: tracks, startAt: 0, context: context)
        dismiss()
    }

    private func playShuffled(context: PlaybackContext) {
        guard !tracks.isEmpty else { return }
        player.playShuffled(songs: tracks, context: context)
        dismiss()
    }

    private func open(_ route: Route) {
        dismiss()
        navigator.open(route)
    }

    private func startArtistRadio(_ artist: Artist) {
        guard let client = session.client else { return }
        dismiss()
        Task {
            var collected = tracks
            if let info = try? await client.artistInfo(id: artist.id) {
                for similar in info.similar.prefix(6) {
                    collected.append(contentsOf: (try? await client.topSongs(artist: similar.name, limit: 5)) ?? [])
                }
            }
            var seen = Set<String>()
            let queue = collected.filter { seen.insert($0.id).inserted }.shuffled()
            guard !queue.isEmpty else { return }
            player.play(
                songs: queue,
                startAt: 0,
                context: PlaybackContext(kind: .radio, title: t("Radio di %@", artist.name), id: artist.id)
            )
        }
    }

    /// I brani servono per riprodurre, scaricare e accodare: si chiedono
    /// all'apertura, perché la card di partenza non li porta con sé.
    private func loadTracks() async {
        guard let client = session.client, tracks.isEmpty else { return }
        switch target {
        case .album(let album):
            tracks = (try? await client.album(id: album.id).tracks) ?? []
        case .playlist(let playlist):
            tracks = (try? await client.playlist(id: playlist.id).tracks) ?? []
        case .artist(let artist):
            tracks = (try? await client.topSongs(artist: artist.name, limit: 20)) ?? []
        case .mix(let mix):
            tracks = (try? await session.ruscello?.mix(mix.id).songs) ?? []
        }
    }
}

extension View {
    /// Apre il menu contestuale tenendo premuto, senza disturbare il tocco
    /// normale che porta alla pagina.
    @ViewBuilder
    func collectionContextMenu(_ target: CollectionTarget?, in navigator: Navigator) -> some View {
        if let target {
            simultaneousGesture(
                LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                    Haptics.impact()
                    navigator.contextTarget = target
                }
            )
            .onRightClick { navigator.contextTarget = target }
        } else {
            self
        }
    }

    /// Variante per le voci della libreria, che portano con sé l'elemento.
    func collectionContextMenu(_ entry: LibraryEntry, in navigator: Navigator) -> some View {
        collectionContextMenu(entry.target, in: navigator)
    }
}
