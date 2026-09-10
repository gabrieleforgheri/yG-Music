import SwiftUI

/// Pagina di un album: copertina che si rimpicciolisce scorrendo, gradiente
/// preso dalla copertina, riga di azioni e lista tracce numerata.
struct AlbumView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.dismiss) private var dismiss

    let albumId: String
    let placeholderTitle: String

    @State private var album: Album?
    @State private var moreByArtist: [Album] = []
    @State private var tint: Color = Theme.Color.artworkPlaceholder
    @State private var scrollOffset: CGFloat = 0
    @State private var songMenuTarget: Song?
    @State private var isSheetPresented = false
    @State private var errorMessage: String?
    @State private var findText = ""
    @State private var isFindRevealed = false

    /// Lato della copertina a riposo. Nell'originale occupa circa il 62% della
    /// larghezza dello schermo e parte subito sotto la barra di stato.
    private var artworkSize: CGFloat { min(260, UIScreen.main.bounds.width * 0.62) }

    private var allTracks: [Song] { album?.tracks ?? [] }

    /// Le tracce mostrate, filtrate dalla ricerca interna alla pagina.
    private var tracks: [Song] {
        guard !findText.isEmpty else { return allTracks }
        return allTracks.filter {
            $0.title.localizedCaseInsensitiveContains(findText)
                || ($0.artist ?? "").localizedCaseInsensitiveContains(findText)
        }
    }
    private var isCurrentAlbumPlaying: Bool {
        player.isPlaying && allTracks.contains { $0.id == player.currentSong?.id }
    }

    var body: some View {
        ZStack(alignment: .top) {
            DetailBackground(tint: tint, scrollOffset: scrollOffset)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if isFindRevealed {
                        FindOnPageField(text: $findText) { findText = "" }
                    }
                    artworkHeader
                    titleBlock
                    actionRow
                    trackList
                    footer
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)
            // Tirando giù la pagina compare la barra di ricerca, come nell'originale.
            .onChange(of: scrollOffset) { _, offset in
                let reveal = FindOnPageReveal.shouldReveal(
                    isRevealed: isFindRevealed,
                    scrollOffset: offset,
                    hasText: !findText.isEmpty
                )
                if reveal != isFindRevealed {
                    withAnimation(Theme.Motion.control) { isFindRevealed = reveal }
                }
            }

            CollapsingNavBar(
                title: album?.name ?? placeholderTitle,
                progress: navBarProgress,
                tint: tint,
                onBack: { dismiss() },
                trailing: {
                    IconButton(
                        systemName: "ellipsis",
                        size: 18,
                        tint: Theme.Color.textPrimary,
                        accessibilityText: "Altre opzioni per l'album"
                    ) { isSheetPresented = true }
                }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .sheet(item: $songMenuTarget) { SongActionSheet(song: $0) }
        .sheet(isPresented: $isSheetPresented) {
            if let album { AlbumActionSheet(album: album) }
        }
        .alert("Non è stato possibile caricare l'album", isPresented: .constant(errorMessage != nil)) {
            Button("Riprova") { Task { await load() } }
            Button("Chiudi", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    /// Quanto è avanzata la transizione della barra: 0 trasparente, 1 opaca col titolo.
    private var navBarProgress: CGFloat {
        min(1, max(0, (scrollOffset - artworkSize * 0.45) / 60))
    }

    // MARK: Intestazione

    /// La copertina rimpicciolisce e sbiadisce salendo, restando centrata.
    private var artworkHeader: some View {
        let shrink = min(1, max(0, scrollOffset / (artworkSize * 1.2)))
        let size = artworkSize * (1 - shrink * 0.35)

        return Artwork(coverArt: album?.coverArt, size: size)
            .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
            .opacity(1 - shrink)
            .frame(maxWidth: .infinity)
            .frame(height: artworkSize)
            .padding(.top, 10)
            .padding(.bottom, 20)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(album?.name ?? placeholderTitle)
                .font(Typography.display)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            if let artist = album?.artist {
                NavigationLink(value: Route.artist(id: album?.artistId ?? "", name: artist)) {
                    HStack(spacing: 8) {
                        ArtistAvatar(artistId: album?.artistId, size: 24)
                        Text(artist)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .disabled((album?.artistId ?? "").isEmpty)
            }

            Text(metadataLine)
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 14)
    }

    /// "Album • 2007". Il server non espone la data di uscita completa
    /// (`releaseDate` arriva vuoto), quindi si mostra l'anno.
    private var metadataLine: String {
        guard let year = album?.year, year > 0 else { return "Album" }
        return "Album • \(year)"
    }

    // MARK: Riga di azioni

    private var actionRow: some View {
        HStack(spacing: 20) {
            Button {
                if let album { library.toggleSave(album: album) }
            } label: {
                Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 24))
                    .foregroundStyle(isSaved ? Theme.Color.accent : Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(isSaved ? "Rimuovi dalla libreria" : "Salva nella libreria")

            DownloadButton(state: downloads.state(forCollection: albumId)) {
                downloads.toggle(downloadRecord, songs: allTracks)
            }

            Button {
                isSheetPresented = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Altre opzioni per l'album")

            Spacer()

            Button {
                player.shuffleEnabled.toggle()
                if player.shuffleEnabled, !allTracks.isEmpty, player.currentSong == nil {
                    player.playShuffled(songs: allTracks, context: context)
                }
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 22))
                    .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            PrimaryPlayButton(isPlaying: isCurrentAlbumPlaying) {
                if isCurrentAlbumPlaying {
                    player.pause()
                } else if allTracks.contains(where: { $0.id == player.currentSong?.id }) {
                    player.resume()
                } else {
                    player.play(songs: allTracks, startAt: 0, context: context)
                }
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 16)
    }

    /// Dati salvati insieme ai file, per poter mostrare l'album anche senza rete.
    private var downloadRecord: DownloadedCollection {
        DownloadedCollection(
            id: albumId,
            kind: .album,
            title: album?.name ?? placeholderTitle,
            subtitle: album?.artist ?? "",
            coverArt: album?.coverArt,
            songIds: allTracks.map(\.id)
        )
    }

    private var isSaved: Bool {
        guard let album else { return false }
        return library.isSaved(album)
    }

    private var context: PlaybackContext {
        PlaybackContext(kind: .album, title: album?.name ?? placeholderTitle, id: albumId)
    }

    // MARK: Tracce

    private var trackList: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, song in
                SongRow(
                    song: song,
                    style: .plain,
                    isCurrent: player.currentSong?.id == song.id,
                    onTap: { player.play(songs: tracks, startAt: index, context: context) },
                    onMenu: { songMenuTarget = song }
                )
                .padding(.horizontal, Theme.Metric.screenPadding)
            }

            if tracks.isEmpty {
                if !findText.isEmpty {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: "Nessun brano trovato",
                        message: "Nessuna traccia di questo album corrisponde a \"\(findText)\"."
                    )
                    .padding(.vertical, 40)
                } else {
                    ProgressView()
                        .tint(Theme.Color.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                }
            }
        }
    }

    // MARK: Piè di pagina

    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let created = album?.created, let date = Self.parseDate(created) {
                Text(date.formatted(.dateTime.day().month(.wide).year()))
                    .font(Typography.caption)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .padding(.horizontal, Theme.Metric.screenPadding)
            }

            if !moreByArtist.isEmpty, let artist = album?.artist {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader("Altro di \(artist)")
                    Shelf(items: moreByArtist) { other in
                        NavigationLink(value: Route.album(id: other.id, title: other.name)) {
                            ShelfCard(
                                coverArt: other.coverArt,
                                title: other.name,
                                subtitle: other.year.map(String.init)
                            )
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.97))
                    }
                }
            }
        }
        .padding(.top, 20)
    }

    // MARK: Caricamento

    private func load() async {
        // Senza server si mostra quello che è già stato scaricato.
        if connectivity.isOffline, let local = localAlbum() {
            album = local
            return
        }
        guard let client = session.client else { return }
        do {
            let loaded = try await client.album(id: albumId)
            album = loaded
            downloads.restoreState(forCollection: albumId, songs: loaded.tracks)

            // Tinta dell'intestazione e dati dell'artista viaggiano in parallelo:
            // in sequenza l'avatar comparirebbe con secondi di ritardo.
            async let tintTask: Color? = {
                if let cached = await DominantColorCache.shared.cached(for: loaded.coverArt) {
                    return cached
                }
                return await DominantColorCache.shared.resolve(
                    key: loaded.coverArt,
                    url: client.coverArtURL(loaded.coverArt, size: 160)
                )
            }()

            async let artistTask: Artist? = {
                guard let artistId = loaded.artistId, !artistId.isEmpty else { return nil }
                return try? await client.artist(id: artistId)
            }()

            if let resolved = await tintTask {
                tint = resolved
            }

            if let artist = await artistTask {
                moreByArtist = artist.albums
                    .filter { $0.id != albumId }
                    .sorted { ($0.year ?? 0) > ($1.year ?? 0) }
                    .prefix(10)
                    .map { $0 }
            }
        } catch {
            connectivity.reportFailure(error)
            // Se la copia locale esiste, l'errore di rete non deve svuotare la pagina.
            if let local = localAlbum() {
                album = local
            } else {
                errorMessage = (error as? SubsonicError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    /// Ricompone l'album dai dati salvati insieme ai file scaricati.
    private func localAlbum() -> Album? {
        let tracks = downloads.songs(inCollection: albumId)
        guard !tracks.isEmpty else { return nil }
        let record = downloads.collections.first { $0.id == albumId }
        return Album(
            id: albumId,
            name: record?.title ?? placeholderTitle,
            artist: record?.subtitle ?? tracks.first?.artist,
            artistId: tracks.first?.artistId,
            coverArt: record?.coverArt ?? tracks.first?.coverArt,
            songCount: tracks.count,
            duration: tracks.reduce(0) { $0 + ($1.duration ?? 0) },
            year: tracks.first?.year,
            genre: tracks.first?.genre,
            created: nil,
            starred: nil,
            playCount: nil,
            song: tracks
        )
    }

    // MARK: Formattazione

    static func formatTotalDuration(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 {
            return minutes > 0 ? "\(hours) h \(minutes) min" : "\(hours) h"
        }
        return "\(max(1, minutes)) min"
    }

    static func parseDate(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }
}

/// Barra superiore che compare scorrendo: freccia indietro sempre visibile,
/// titolo e fondo che sfumano dentro.
struct CollapsingNavBar<Trailing: View>: View {

    let title: String
    /// Da 0 (trasparente) a 1 (fondo pieno con titolo).
    let progress: CGFloat
    var tint: Color = Theme.Color.base
    /// Il cerchio scuro dietro la freccia serve solo dove sotto c'è una foto,
    /// come nella pagina dell'artista.
    var showsBackdropCircle: Bool = false
    var onBack: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(
                        Circle()
                            .fill(Color.black.opacity(showsBackdropCircle ? 0.28 * (1 - progress) : 0))
                            .frame(width: 32, height: 32)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Indietro")

            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .opacity(progress)

            Spacer(minLength: 0)

            trailing()
        }
        .padding(.horizontal, 8)
        .frame(height: 48)
        .background(
            tint.opacity(progress)
                .ignoresSafeArea(edges: .top)
        )
    }
}

/// Menu contestuale dell'album.
struct AlbumActionSheet: View {

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var navigator: Navigator
    @Environment(\.dismiss) private var dismiss

    let album: Album

    @State private var isChoosingPlaylist = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.Color.base.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            Artwork(coverArt: album.coverArt, size: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.name)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(Theme.Color.textPrimary)
                                    .lineLimit(2)
                                Text(album.artist ?? "")
                                    .font(Typography.subtitle)
                                    .foregroundStyle(Theme.Color.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.vertical, 16)

                        Divider()
                            .overlay(Theme.Color.divider)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.bottom, 8)

                        ActionRow(
                            symbol: library.isSaved(album) ? "checkmark.circle.fill" : "plus.circle",
                            title: library.isSaved(album) ? "Rimuovi dalla libreria" : "Salva nella libreria",
                            tint: library.isSaved(album) ? Theme.Color.accent : Theme.Color.textPrimary
                        ) {
                            library.toggleSave(album: album)
                        }

                        ActionRow(symbol: "plus.circle", title: "Aggiungi a una playlist") {
                            isChoosingPlaylist = true
                        }

                        ActionRow(symbol: "list.bullet", title: "Aggiungi alla coda") {
                            player.addToQueue(album.tracks)
                            dismiss()
                        }

                        if let artistId = album.artistId, let artist = album.artist, !artistId.isEmpty {
                            ActionRow(symbol: "person", title: "Vai all'artista") {
                                dismiss()
                                navigator.open(.artist(id: artistId, name: artist))
                            }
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
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Color.base)
        .sheet(isPresented: $isChoosingPlaylist) {
            PlaylistPickerSheet(songIds: album.tracks.map(\.id))
        }
    }
}
