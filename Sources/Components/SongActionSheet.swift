import SwiftUI

/// Menu contestuale di un brano, aperto dai tre puntini.
/// Riproduce l'ordine di voci del menu originale, meno quelle senza corrispondenza
/// in una libreria personale (condivisione social, code collaborative).
struct SongActionSheet: View {

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigator: Navigator
    @Environment(\.dismiss) private var dismiss

    let song: Song
    /// Vero quando il menu è aperto dalla riproduzione a schermo intero:
    /// per mostrare la pagina di destinazione va chiusa anche quella.
    var opensOverNowPlaying: Bool = false

    @State private var isChoosingPlaylist = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.Color.base.ignoresSafeArea()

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

                        ActionRow(symbol: "text.line.first.and.arrowtriangle.forward", title: "Riproduci dopo") {
                            player.playNext([song])
                            dismiss()
                        }

                        ActionRow(symbol: "list.bullet", title: "Aggiungi alla coda") {
                            player.addToQueue([song])
                            dismiss()
                        }

                        ActionRow(symbol: "dot.radiowaves.left.and.right", title: "Vai alla radio del brano") {
                            startRadio()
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

                        ActionRow(symbol: "info.circle", title: "Mostra crediti") {
                            // I crediti disponibili sono già tutti nell'intestazione del menu.
                        }
                    }
                    .padding(.bottom, 32)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Chiudi") { dismiss() }
                        .font(Typography.button)
                        .foregroundStyle(Theme.Color.textPrimary)
                }
            }
            .toolbarBackground(Theme.Color.base, for: .navigationBar)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Color.base)
        .sheet(isPresented: $isChoosingPlaylist) {
            PlaylistPickerSheet(songIds: [song.id])
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Artwork(coverArt: song.coverArt, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.system(size: 16, weight: .bold))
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
                    context: PlaybackContext(kind: .radio, title: "Radio di \(song.title)", id: song.id)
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
        .buttonStyle(.plain)
    }
}

struct ActionRowLabel: View {

    let symbol: String
    let title: String
    var tint: Color = Theme.Color.textPrimary

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 19))
                .frame(width: 24)
            Text(title)
                .font(Typography.rowTitle)
            Spacer(minLength: 0)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, Theme.Metric.screenPadding)
        .frame(height: 52)
        .contentShape(Rectangle())
    }
}

/// Elenco delle playlist a cui aggiungere i brani scelti, più la voce per crearne una nuova.
struct PlaylistPickerSheet: View {

    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    let songIds: [String]

    @State private var isCreating = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.Color.base.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 0) {
                        ActionRow(symbol: "plus", title: "Nuova playlist") {
                            isCreating = true
                        }

                        ForEach(library.playlists) { playlist in
                            Button {
                                Task {
                                    await library.addSongs(songIds, toPlaylist: playlist.id)
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Artwork(
                                        coverArt: playlist.coverArt,
                                        size: 48,
                                        placeholderSymbol: "music.note.list"
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(playlist.name)
                                            .font(Typography.rowTitle)
                                            .foregroundStyle(Theme.Color.textPrimary)
                                            .lineLimit(1)
                                        Text("\(playlist.songCount ?? 0) brani")
                                            .font(Typography.subtitle)
                                            .foregroundStyle(Theme.Color.textSecondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, Theme.Metric.screenPadding)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        if library.playlists.isEmpty {
                            EmptyStateView(
                                symbol: "music.note.list",
                                title: "Nessuna playlist",
                                message: "Creane una per iniziare a raccogliere i tuoi brani."
                            )
                            .padding(.top, 40)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            .navigationTitle("Aggiungi a una playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Chiudi") { dismiss() }
                        .font(Typography.button)
                        .foregroundStyle(Theme.Color.textPrimary)
                }
            }
            .toolbarBackground(Theme.Color.base, for: .navigationBar)
        }
        .presentationBackground(Theme.Color.base)
        .alert("Nuova playlist", isPresented: $isCreating) {
            TextField("Nome della playlist", text: $newName)
            Button("Annulla", role: .cancel) { newName = "" }
            Button("Crea") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                newName = ""
                Task {
                    await library.createPlaylist(named: name, songIds: songIds)
                    dismiss()
                }
            }
        }
    }
}
