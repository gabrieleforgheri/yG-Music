import SwiftUI

/// Pagina di un album: copertina che si rimpicciolisce scorrendo, gradiente
/// preso dalla copertina, riga di azioni e lista tracce numerata.
struct AlbumView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var navigator: Navigator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.desktopMainWidth) private var mainWidth

    let albumId: String
    let placeholderTitle: String
    /// Da un link a un brano (`?brano=` nella webapp): si scorre fino a lui e lo si evidenzia.
    var linkedSongId: String? = nil
    @State private var flashedSongId: String?

    @State private var album: Album?
    @State private var moreByArtist: [Album] = []
    @State private var tint: Color = Theme.Color.artworkPlaceholder
    @State private var scrollOffset: CGFloat = 0
    @State private var songMenuTarget: Song?
    @State private var isSheetPresented = false
    @State private var errorMessage: String?
    @State private var savedInTarget: Song?
    @State private var isArtworkFullScreen = false

    /// Lato della copertina a riposo. Nell'originale occupa circa il 62% della
    /// larghezza dello schermo e parte subito sotto la barra di stato.
    private var artworkSize: CGFloat { Hero.artSize(232, 0.58, mainWidth) }

    private var allTracks: [Song] { album?.tracks ?? [] }

    private var tracks: [Song] { allTracks }
    private var isCurrentAlbumPlaying: Bool {
        player.isPlaying && allTracks.contains { $0.id == player.currentSong?.id }
    }

    var body: some View {
        ZStack(alignment: .top) {
            DetailBackground(tint: tint, scrollOffset: scrollOffset)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HeroStack { artworkHeader } info: { titleBlock }
                            .onRightClick { isSheetPresented = true }
                        actionRow
                        trackList
                        footer
                    }
                    .padding(.bottom, MainTabView.bottomContentInset)
                    .background(ScrollOffsetReader(offset: $scrollOffset))
                }
                .coordinateSpace(name: ScrollOffsetReader.space)
                .onChange(of: allTracks.count) { _, _ in
                    guard let linkedSongId, flashedSongId == nil, allTracks.contains(where: { $0.id == linkedSongId }) else { return }
                    proxy.scrollTo(linkedSongId, anchor: .center)
                    flashedSongId = linkedSongId
                    // al giro dopo: prima si deve vedere acceso, poi sfuma
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        withAnimation(.easeOut(duration: 2.4)) { flashedSongId = "" }
                    }
                }
            }

            CollapsingNavBar(
                title: album?.name ?? placeholderTitle,
                progress: navBarProgress,
                tint: tint,
                onBack: { dismiss() },
                trailing: { EmptyView() }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .slideUpSheet(item: $songMenuTarget, heightRatio: 0.62) {
            SongActionSheet(song: $0, list: (albumId, album?.name ?? placeholderTitle))
        }
        .slideUpSheet(item: $savedInTarget, heightRatio: 0.62) { SavedInSheet(song: $0) }
        .appCover(isPresented: $isArtworkFullScreen) {
            ArtworkViewer(coverArt: album?.coverArt, tint: tint)
        }
        #if DEBUG
        .onChange(of: allTracks.count) { _, count in
            if DebugAutoLogin.opensSongMenu, count > 0, songMenuTarget == nil {
                songMenuTarget = allTracks.first
            }
        }
        #endif
        .slideUpSheet(isPresented: $isSheetPresented, heightRatio: 0.5) {
            if let album { AlbumActionSheet(album: album) }
        }
        .appAlert("Non è stato possibile caricare l'album", isPresented: .constant(errorMessage != nil)) {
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
        let shrink = Platform.isDesktop ? 0 : min(1, max(0, scrollOffset / (artworkSize * 1.2)))
        let size = artworkSize * (1 - shrink * 0.35)

        return Artwork(coverArt: album?.coverArt, size: size)
            .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
            .desktopCursor(.hand)
            .onTapGesture { isArtworkFullScreen = true }
            .opacity(1 - shrink)
            .heroArtFrame(artworkSize, top: 10, bottom: 20)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(album?.name ?? placeholderTitle)
                .font(Hero.titleFont(album?.name ?? placeholderTitle, mainWidth))
                .accessibilityIdentifier("album.title")
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            if let artist = album?.artist {
                NavigationLink(value: Route.artist(id: album?.artistId ?? "", name: artist)) {
                    HStack(spacing: 8) {
                        ArtistAvatar(artistId: album?.artistId, size: 24)
                        Text(artist)
                            .font(Typography.system(14, .bold))
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.hand)
                .disabled((album?.artistId ?? "").isEmpty)
            }

            Text(metadataLine)
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .heroInfoPadding(bottom: 12)
    }

    /// "Album • 2007". Il server non espone la data di uscita completa
    /// (`releaseDate` arriva vuoto), quindi si mostra l'anno.
    private var metadataLine: String {
        guard let year = album?.year, year > 0 else { return t("Album") }
        return t("Album • %@", String(year))
    }

    // MARK: Riga di azioni

    private var actionRow: some View {
        HStack(spacing: 20) {
            Button {
                guard let album else { return }
                // Stesso ritorno tattile del "+" sui singoli brani.
                if !isSaved { Haptics.check() }
                library.toggleSave(album: album)
            } label: {
                Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                    .font(Typography.system(24))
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
                    .font(Typography.system(20))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Altre opzioni per l'album")

            Spacer()

            Button {
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(Typography.system(22))
                    .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            PrimaryPlayButton(isPlaying: isCurrentAlbumPlaying) {
                if isCurrentAlbumPlaying {
                    player.pause()
                } else if allTracks.contains(where: { $0.id == player.currentSong?.id }) {
                    player.resume()
                } else if player.shuffleEnabled {
                    // Con la riproduzione casuale accesa il pulsante play parte
                    // mescolato: prima ignorava l'interruttore e partiva in ordine.
                    player.playShuffled(songs: allTracks, context: context)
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
                    showsSaveButton: true,
                    onTap: { player.play(songs: tracks, startAt: index, context: context) },
                    onMenu: { songMenuTarget = song },
                    onSavedTapped: { savedInTarget = $0 },
                    index: index,
                    listId: albumId,
                    select: SongSelect(list: "album:" + albumId, row: index, songs: { tracks })
                )
                .padding(.horizontal, Theme.Metric.screenPadding)
                .background(Theme.Color.textPrimary.opacity(flashedSongId == song.id ? 0.18 : 0))
                .id(song.id)
                .swipeToQueue(song)
            }

            if tracks.isEmpty {
                ProgressView()
                    .tint(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            }
        }
    }

    // MARK: Piè di pagina

    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: 24) {
            // come il piè di pagina di Spotify: data di uscita completa, brani e durata, etichetta
            if album != nil, !allTracks.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if let date = album?.releaseDate?.date ?? album?.created.flatMap(Self.parseDate) {
                        Text(date.formatted(.dateTime.day().month(.wide).year()))
                            .font(Typography.system(14))
                            .foregroundStyle(Theme.Color.textPrimary)
                    }
                    Text(tCount(allTracks.count, one: "1 brano", many: "%lld brani") + ", "
                        + Self.formatTotalDuration(album?.duration ?? allTracks.reduce(0) { $0 + ($1.duration ?? 0) }))
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Color.textSecondary)
                    if let labels = album?.recordLabels, !labels.isEmpty {
                        Text(labels.map(\.name).joined(separator: ", "))
                            .font(Typography.system(11))
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
                .padding(.horizontal, Theme.Metric.screenPadding)
            }

            if !moreByArtist.isEmpty, let artist = album?.artist {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(t("Altro di %@", artist))
                    Shelf(items: moreByArtist) { other in
                        NavigationLink(value: Route.album(id: other.id, title: other.name)) {
                            ShelfCard(
                                coverArt: other.coverArt,
                                title: other.name,
                                subtitle: other.year.map(String.init)
                            )
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.97))
                        .collectionContextMenu(.album(other), in: navigator)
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
            downloads.resync(collectionId: albumId, songs: loaded.tracks)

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
                    .font(Typography.system(19, .semibold))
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
                .font(Typography.system(16, .bold))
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
    @Environment(\.sheetDismiss) private var dismiss

    let album: Album

    @State private var isChoosingPlaylist = false

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Artwork(coverArt: album.coverArt, size: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(album.name)
                                .font(Typography.system(16, .bold))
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
                .padding(.top, 6)
                .padding(.bottom, 32)
            }
        }
        .slideUpSheet(isPresented: $isChoosingPlaylist, heightRatio: 0.8) {
            PlaylistPickerSheet(songIds: album.tracks.map(\.id))
        }
    }
}
