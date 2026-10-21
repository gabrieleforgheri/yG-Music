import SwiftUI

/// Pagina di una playlist: copertina, nome, autore, riga di azioni,
/// la fila di comandi (Aggiungi, Modifica, Ordina, Nome e dettagli) e i brani.
struct PlaylistView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.dismiss) private var dismiss

    let playlistId: String
    let placeholderName: String

    @State private var playlist: Playlist?
    @State private var tint: Color = Theme.Color.artworkPlaceholder
    @State private var scrollOffset: CGFloat = 0
    @State private var songMenuTarget: Song?
    @State private var savedInTarget: Song?
    @State private var isArtworkFullScreen = false

    @State private var isFinding = false
    @State private var isMenuPresented = false
    /// La barra "Cerca in questa pagina" compare tirando giù la pagina e
    /// resta finché la pagina non viene scorsa in su.
    @State private var isFindBarVisible = false

    /// Salvati per playlist: cambiare schermata non deve azzerarli.
    @AppStorage("playlistSort") private var storedSort: String = PlaylistSort.custom.rawValue
    @AppStorage("playlistSortDescending") private var isDescending = false

    private var sort: PlaylistSort {
        get { PlaylistSort(rawValue: storedSort) ?? .custom }
        nonmutating set { storedSort = newValue.rawValue }
    }
    @State private var isSortPresented = false
    @State private var isEditPresented = false
    @State private var isDetailsPresented = false
    @State private var isAddPresented = false
    @State private var isConfirmingDelete = false

    // Sul Mac: "Cerca in questa pagina" filtra la lista sul posto, e le righe di una
    // playlist propria si riordinano trascinandole (`Playlist.svelte`, `layout.desktop`).
    @State private var filter = ""
    @State private var isFilterOpen = false
    @FocusState private var isFilterFocused: Bool
    /// Dove cadrebbero i brani trascinati (fra 0 e il numero dei brani).
    @State private var dropAt: Int?
    /// L'ordine appena scelto, finché il server non lo conferma.
    @State private var pendingOrder: [Song]?

    @Environment(\.desktopMainWidth) private var mainWidth
    private var artworkSize: CGFloat { Hero.artSize(232, 0.58, mainWidth) }

    /// Ordinamenti offerti dal comando "Ordina".
    enum PlaylistSort: String, CaseIterable, Identifiable {
        case custom = "Ordine personalizzato"
        case title = "Titolo"
        case artist = "Artista"
        case album = "Album"
        case added = "Aggiunti di recente"

        var id: String { rawValue }
    }

    private var allTracks: [Song] { pendingOrder ?? playlist?.tracks ?? [] }

    // Su Ruscello l'id dice che playlist è: le proprie si modificano; quelle di Deezer
    // (`dp-`) e di un altro utente (pubbliche, o da un link) si ascoltano soltanto.
    private var isDeezer: Bool { playlistId.hasPrefix("dp-") }
    private var isOwn: Bool {
        guard session.isRuscello else { return true }
        let me = session.me?.username ?? session.username
        return !isDeezer && !playlistId.hasPrefix("mx-") && (playlist?.owner == nil || playlist?.owner == me)
    }

    /// Lo Smart Shuffle vale da 15 brani (come `player.smartOk`).
    private var smartOk: Bool { session.isRuscello && !playlistId.hasPrefix("mx-") && allTracks.count >= 15 }
    private var isSmartOn: Bool { smartOk && player.q.shuffle && player.q.smart == true }
    /// I consigli dello Smart Shuffle in mezzo alle righe, come Spotify.
    @State private var picks: [Song] = []
    /// "Consigliati" in fondo a una playlist propria.
    @State private var recommended: [Song] = []
    @State private var recommendedPage = 0
    @State private var isLoadingRecommended = false

    private var rows: [PickRow] { PickRow.interleave(tracks, picks) }

    /// Brani mostrati: ordinati come richiesto e filtrati dalla ricerca di pagina.
    private var tracks: [Song] {
        var result = allTracks
        switch sort {
        case .custom:
            break
        case .title:
            result.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist:
            result.sort { ($0.artist ?? "").localizedCaseInsensitiveCompare($1.artist ?? "") == .orderedAscending }
        case .album:
            result.sort { ($0.album ?? "").localizedCaseInsensitiveCompare($1.album ?? "") == .orderedAscending }
        case .added:
            // Nella playlist l'ordine salvato è quello di inserimento.
            break
        }
        if isDescending { result.reverse() }
        let words = filter.trimmingCharacters(in: .whitespaces)
        if !words.isEmpty {
            result = result.filter { song in
                [song.title, song.artist ?? "", song.album ?? ""].contains { $0.localizedCaseInsensitiveContains(words) }
            }
        }
        return result
    }

    /// Solo nell'ordine della playlist, senza ricerca e senza consigli fra le righe.
    private var isReorderable: Bool {
        Platform.isDesktop && isOwn && sort == .custom && !isDescending && filter.isEmpty && picks.isEmpty
    }

    private var isPlayingThisPlaylist: Bool {
        player.isPlaying && player.context.kind == .playlist && player.context.id == playlistId
    }

    private var context: PlaybackContext {
        PlaybackContext(kind: .playlist, title: playlist?.name ?? placeholderName, id: playlistId)
    }

    var body: some View {
        ZStack(alignment: .top) {
            DetailBackground(tint: tint, scrollOffset: scrollOffset)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if isFindBarVisible {
                        findBar
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    HeroStack { artworkHeader } info: { titleBlock }
                        .onRightClick { isMenuPresented = true }
                    if Platform.isDesktop {
                        desktopActionRow
                        commandRow
                        DesktopTrackHeader()
                    } else {
                        actionRow
                        commandRow
                    }
                    trackList
                    recommendedSection
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)
            // Tirando giù la pagina spunta la barra di ricerca, e tutto scende
            // di quel tanto, come nell'originale; scorrendo in su sparisce.
            .onChange(of: scrollOffset) { _, offset in
                if offset < -FindOnPageReveal.pullThreshold, !isFindBarVisible {
                    withAnimation(Theme.Motion.sheet) { isFindBarVisible = true }
                } else if offset > 60, isFindBarVisible {
                    withAnimation(Theme.Motion.control) { isFindBarVisible = false }
                }
            }

            CollapsingNavBar(
                title: playlist?.name ?? placeholderName,
                progress: min(1, max(0, (scrollOffset - artworkSize * 0.45) / 60)),
                tint: tint,
                onBack: { dismiss() },
                trailing: { EmptyView() }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        // ⌘F sul Mac, se questa è la pagina in vista
        .onReceive(DesktopLayout.shared.$findInPage.dropFirst()) { _ in
            guard case .playlist(let id, _) = DesktopLayout.shared.path.last, id == playlistId else { return }
            isFilterOpen = true
            isFilterFocused = true
        }
        .task { await load() }
        .task(id: isSmartOn) { picks = isSmartOn ? await player.smartPicks(for: playlistId) : [] }
        #if DEBUG
        .onAppear {
            if DebugAutoLogin.opensDetails {
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    isDetailsPresented = true
                }
            }
        }
        #endif
        .slideUpSheet(item: $songMenuTarget, heightRatio: 0.62) {
            // "Nascondi il brano" solo dove non si può togliere: nelle playlist non proprie
            let song = $0
            SongActionSheet(
                song: song,
                list: isOwn ? nil : (playlistId, playlist?.name ?? placeholderName),
                // sul telefono è nel menu della pressione lunga
                onRemoveFromPlaylist: Platform.isDesktop && isOwn ? { Task { await remove(song) } } : nil
            )
        }
        .slideUpSheet(item: $savedInTarget, heightRatio: 0.62) { SavedInSheet(song: $0) }
        .appCover(isPresented: $isArtworkFullScreen) {
            ArtworkViewer(coverArt: playlist?.coverArt ?? allTracks.first?.coverArt, tint: tint)
        }
        .slideUpSheet(isPresented: $isMenuPresented, heightRatio: 0.55) {
            PlaylistActionSheet(
                name: playlist?.name ?? placeholderName,
                owner: playlist?.owner ?? session.username,
                coverArt: playlist?.coverArt ?? allTracks.first?.coverArt,
                onAdd: { isAddPresented = true },
                onEdit: { isEditPresented = true },
                onDetails: { isDetailsPresented = true },
                onDownload: { downloads.toggle(downloadRecord, songs: allTracks) },
                downloadState: downloads.state(forCollection: playlistId),
                onDelete: { isConfirmingDelete = true },
                isOwn: isOwn,
                shareURL: session.isRuscello ? playlist.flatMap { YGLink.playlist($0, base: session.client?.server.baseURL) } : nil
            )
        }
        .appCover(isPresented: $isFinding) {
            FindInListView(
                title: "Cerca in questa playlist",
                songs: allTracks,
                context: context
            )
        }
        .slideUpSheet(isPresented: $isDetailsPresented, heightRatio: 0.55) {
            PlaylistDetailsSheet(
                playlistId: playlistId,
                name: playlist?.name ?? placeholderName,
                comment: playlist?.comment ?? "",
                coverArt: playlist?.coverArt ?? allTracks.first?.coverArt,
                isPublic: playlist?.isPublic ?? false,
                hasCustomCover: playlist?.coverArt != nil,
                onDelete: {
                    await library.deletePlaylist(playlistId)
                    dismiss()
                }
            ) { await load() }
        }
        .slideUpSheet(isPresented: $isAddPresented, heightRatio: 0.92) {
            AddSongsSheet(playlistId: playlistId) { await load() }
        }
        .slideUpSheet(isPresented: $isEditPresented, heightRatio: 0.92) {
            PlaylistEditView(
                playlistId: playlistId,
                name: playlist?.name ?? placeholderName,
                tracks: allTracks
            ) { await load() }
        }
        .slideUpSheet(isPresented: $isSortPresented, heightRatio: 0.56) {
            SortSheet(
                options: PlaylistSort.allCases,
                label: { $0.rawValue },
                selection: Binding(get: { sort }, set: { sort = $0 }),
                isDescending: $isDescending
            )
        }
        .appAlert("Eliminare la playlist?", isPresented: $isConfirmingDelete) {
            Button("Annulla", role: .cancel) {}
            Button("Elimina", role: .destructive) {
                Task {
                    await library.deletePlaylist(playlistId)
                    dismiss()
                }
            }
        } message: {
            Text("L'operazione non si può annullare.")
        }
    }

    /// Barra di ricerca dentro la pagina: toccandola si apre la ricerca vera.
    private var findBar: some View {
        Button {
            // La comparsa è animata dalla schermata stessa, non dal sistema.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { isFinding = true }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(Typography.system(16, .semibold))
                Text("Cerca in questa pagina")
                    .font(Typography.system(15, .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.Color.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.Color.textPrimary.opacity(0.18)))
        }
        .buttonStyle(.hand)
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 56)
        .padding(.bottom, 4)
    }

    // MARK: Intestazione

    private var artworkHeader: some View {
        let shrink = Platform.isDesktop ? 0 : min(1, max(0, scrollOffset / (artworkSize * 1.2)))
        let size = artworkSize * (1 - shrink * 0.35)

        return Group {
            if playlist?.coverArt != nil {
                Artwork(coverArt: playlist?.coverArt, size: size)
            } else {
                PlaylistMosaic(songs: allTracks, size: size)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
        .desktopCursor(.hand)
        .onTapGesture { isArtworkFullScreen = true }
        .opacity(1 - shrink)
        .heroArtFrame(artworkSize, top: isFindBarVisible ? 12 : 8, bottom: 16)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if Platform.isDesktop {
                Text(playlist?.isPublic == true ? "Playlist pubblica" : "Playlist")
                    .font(Typography.system(14))
                    .foregroundStyle(Theme.Color.textPrimary)
            }
            Text(playlist?.name ?? placeholderName)
                .font(Hero.titleFont(playlist?.name ?? placeholderName, mainWidth))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            if let comment = playlist?.comment, !comment.isEmpty {
                Text(comment)
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                ProfileAvatar(name: ownerName, size: 22)
                Text(ownerName)
                    .font(Typography.system(14, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
            }

            Text(metadataLine)
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .heroInfoPadding(bottom: 12)
    }

    private var ownerName: String { isDeezer ? "Deezer" : playlist?.owner ?? session.username }

    private var metadataLine: String {
        var parts: [String] = []
        let count = playlist?.songCount ?? allTracks.count
        parts.append(tCount(count, one: "1 brano", many: "%lld brani"))
        if let duration = playlist?.duration, duration > 0 {
            parts.append(AlbumView.formatTotalDuration(duration))
        }
        return parts.joined(separator: " • ")
    }

    // MARK: Azioni

    private var actionRow: some View {
        HStack(spacing: 20) {
            if isDeezer { saveButton }
            downloadButton
            moreButton
            Spacer()
            shuffleButton
            PrimaryPlayButton(isPlaying: isPlayingThisPlaylist, action: playTapped)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 16)
    }

    /// Sul Mac prima play e casuale, a destra la ricerca nella pagina e l'ordinamento.
    private var desktopActionRow: some View {
        HStack(spacing: 24) {
            PrimaryPlayButton(isPlaying: isPlayingThisPlaylist, size: 56, action: playTapped)
            shuffleButton
            if isDeezer { saveButton }
            downloadButton
            moreButton
            Spacer()
            HStack(spacing: 8) {
                Button {
                    isFilterOpen.toggle()
                    isFilterFocused = isFilterOpen
                    if !isFilterOpen { filter = "" }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(Typography.system(16))
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .buttonStyle(.hand)
                .help(t("Cerca in questa pagina"))
                if isFilterOpen || !filter.isEmpty {
                    TextField("", text: $filter, prompt: Text("Cerca in questa pagina").foregroundStyle(Theme.Color.textSecondary))
                        .textFieldStyle(.plain)
                        .font(Typography.system(14))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .tint(Theme.Color.accent)
                        .autocorrectionDisabled()
                        .focused($isFilterFocused)
                        .frame(width: 180)
                        .onKeyPress(.escape) {
                            filter = ""
                            isFilterOpen = false
                            return .handled
                        }
                }
            }
            .padding(.horizontal, isFilterOpen || !filter.isEmpty ? 10 : 0)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(isFilterOpen || !filter.isEmpty ? 0.1 : 0)))

            Button { isSortPresented = true } label: {
                HStack(spacing: 8) {
                    Text(t(sort.rawValue)).font(Typography.system(14))
                    Image(systemName: "list.bullet").font(Typography.system(14))
                }
                .foregroundStyle(Theme.Color.textSecondary)
            }
            .buttonStyle(.hand)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 24)
    }

    private var saveButton: some View {
        let saved = library.isSaved(playlistId: playlistId)
        return Button {
            if !saved { Haptics.check() }
            Task { await library.toggleSave(playlistId: playlistId) }
        } label: {
            Image(systemName: saved ? "checkmark.circle.fill" : "plus.circle")
                .font(Typography.system(24))
                .foregroundStyle(saved ? Theme.Color.accent : Theme.Color.textSecondary)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(saved ? "Rimuovi dalla libreria" : "Salva nella libreria")
    }

    private var downloadButton: some View {
        DownloadButton(state: downloads.state(forCollection: playlistId)) {
            downloads.toggle(downloadRecord, songs: allTracks)
        }
    }

    private var moreButton: some View {
        Button {
            isMenuPresented = true
        } label: {
            Image(systemName: "ellipsis")
                .font(Typography.system(20))
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("Altre opzioni per la playlist")
    }

    private var shuffleButton: some View {
        Button {
            player.toggleShuffle(smartOk: smartOk)
        } label: {
            Image(systemName: "shuffle")
                .font(Typography.system(22))
                .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
                .overlay(alignment: .topTrailing) {
                    if isSmartOn {
                        Image(systemName: "sparkle")
                            .font(Typography.system(9, .bold))
                            .foregroundStyle(Theme.Color.accent)
                            .offset(x: 7, y: -5)
                    }
                }
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")
    }

    private func playTapped() {
        if isPlayingThisPlaylist {
            player.pause()
        } else if player.shuffleEnabled {
            // Con la riproduzione casuale accesa il pulsante play parte
            // mescolato, invece di ignorare l'interruttore.
            player.playShuffled(songs: tracks, context: context)
        } else {
            player.play(songs: tracks, startAt: 0, context: context)
        }
    }

    private var downloadRecord: DownloadedCollection {
        DownloadedCollection(
            id: playlistId,
            kind: .playlist,
            title: playlist?.name ?? placeholderName,
            subtitle: "\(playlist?.songCount ?? allTracks.count) brani",
            coverArt: playlist?.coverArt ?? allTracks.first?.coverArt,
            songIds: allTracks.map(\.id)
        )
    }

    /// La fila di pillole sotto i comandi principali, come nell'originale.
    private var commandRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if isOwn {
                    CommandChip(symbol: "plus", title: "Aggiungi") { isAddPresented = true }
                    // sul Mac si riordina trascinando le righe e l'ordinamento è nella riga sopra
                    if !Platform.isDesktop {
                        CommandChip(symbol: "line.3.horizontal", title: "Modifica") { isEditPresented = true }
                    }
                }
                if !Platform.isDesktop {
                    CommandChip(symbol: "arrow.up.arrow.down", title: "Ordina") { isSortPresented = true }
                }
                if isOwn {
                    CommandChip(symbol: "pencil", title: "Nome e dettagli") { isDetailsPresented = true }
                }
            }
            .padding(.horizontal, Platform.isDesktop ? 24 : Theme.Metric.screenPadding)
        }
        .padding(.bottom, Platform.isDesktop ? 20 : 16)
    }

    // MARK: Brani

    private var trackList: some View {
        LazyVStack(spacing: 0) {
            // per posizione: una playlist può avere lo stesso brano due volte, e con l'id
            // doppio la lista pigra lasciava buchi vuoti
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                switch row {
                case .track(let index, let song):
                    SongRow(
                        song: song,
                        isCurrent: player.currentSong?.id == song.id,
                        showsSaveButton: true,
                        onTap: { player.play(songs: tracks, startAt: index, context: context) },
                        onMenu: { songMenuTarget = song },
                        onSavedTapped: { savedInTarget = $0 },
                        index: index,
                        listId: isOwn ? nil : playlistId,
                        select: SongSelect(
                            list: selectKey, row: index, songs: { tracks },
                            remove: isOwn ? { rows in Task { await remove(rows: rows) } } : nil
                        )
                    )
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .swipeToQueue(song)
                    .phoneRemoveMenu(isOwn) { Task { await remove(song) } }
                    .songDrop(isReorderable) { over in
                        if over { dropAt = index } else if dropAt == index { dropAt = nil }
                    } perform: { _ in drop(before: index) }
                case .pick(let song):
                    SongRow(
                        song: song,
                        onTap: { player.playSuggestion(song, songs: tracks, context: context) },
                        onSuggestAdd: { Task { await addPick(song) } },
                        onSuggestRemove: {
                            picks.removeAll { $0.id == song.id }
                            player.hideSuggestion(song, in: context)
                        }
                    )
                    .padding(.horizontal, Theme.Metric.screenPadding)
                }
            }

            // in fondo alla lista: i brani trascinati vanno dopo l'ultimo
            Color.clear.frame(height: 20)
                .songDrop(isReorderable) { over in
                    if over { dropAt = tracks.count } else if dropAt == tracks.count { dropAt = nil }
                } perform: { _ in drop(before: tracks.count) }

            if tracks.isEmpty {
                EmptyStateView(
                    symbol: "music.note.list",
                    title: filter.isEmpty ? "Questa playlist è vuota" : "Nessun risultato per \"\(filter)\"",
                    message: filter.isEmpty ? "Tocca Aggiungi per riempirla." : nil
                )
                .padding(.top, 50)
            }
        }
        // la riga verde dove cadrebbe il brano trascinato
        .overlay(alignment: .top) {
            if let dropAt {
                Rectangle()
                    .fill(Theme.Color.accent)
                    .frame(height: 2)
                    .padding(.horizontal, 16)
                    .offset(y: CGFloat(dropAt) * Self.rowHeight - 1)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Altezza di una riga sul Mac (`SongRow.desktopRow`).
    private static let rowHeight: CGFloat = 56

    private var selectKey: String { "playlist:" + playlistId }

    /// I brani scelti cadono prima della riga `target` (`tracks.count` = in fondo).
    private func drop(before target: Int) -> Bool {
        let selection = DesktopSelection.shared
        // solo righe di questa stessa playlist: da un'altra lista qui non si aggiunge
        guard isReorderable, selection.list == selectKey else { return false }
        let list = DesktopSelection.moveMany(allTracks, at: selection.sorted, to: target)
        guard list.map(\.id) != allTracks.map(\.id) else { return false }
        selection.clear()
        Task { await saveOrder(list) }
        return true
    }

    private func saveOrder(_ list: [Song]) async {
        guard let client = session.client else { return }
        pendingOrder = list
        if (try? await client.reorderPlaylist(playlistId, songIds: list.map(\.id), previousCount: list.count)) == nil {
            toast(t("Non è stato possibile salvare"))
        }
        await load()
        pendingOrder = nil
        await library.refresh()
    }

    /// Il "+" su un consiglio fra le righe: entra nella playlist e al suo posto arrivano i simili.
    private func addPick(_ song: Song) async {
        guard let more = await player.addSuggestion(song, in: context),
              let index = picks.firstIndex(where: { $0.id == song.id })
        else { return }
        picks.replaceSubrange(index...index, with: more)
        await load()
    }

    // MARK: Consigliati

    /// Come Spotify, in fondo a una playlist propria: brani che ci stanno bene. Il "+" ne
    /// aggiunge uno, Aggiorna ne mostra altri. Non quelli già fra le righe.
    @ViewBuilder
    private var recommendedSection: some View {
        let shown = recommended.filter { song in !picks.contains { $0.id == song.id } }
        if isOwn, !shown.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Consigliati")
                    .font(Typography.system(22, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                Text("In base a quello che c’è in questa playlist")
                    .font(Typography.system(14))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, song in
                    SongRow(
                        song: song,
                        onTap: {
                            player.play(
                                songs: shown,
                                startAt: index,
                                context: PlaybackContext(kind: .playlist, title: t("Consigliati per %@", playlist?.name ?? placeholderName), id: nil)
                            )
                        },
                        onSuggestAdd: { Task { await addRecommended(song) } }
                    )
                }
                Button("Aggiorna") { Task { await loadRecommended(page: recommendedPage + 1) } }
                    .font(Typography.system(14, .bold))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .disabled(isLoadingRecommended)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 12)
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.top, 40)
        }
    }

    private func loadRecommended(page: Int) async {
        isLoadingRecommended = true
        recommended = await player.recommended(for: playlistId, page: page)
        recommendedPage = page
        isLoadingRecommended = false
    }

    private func addRecommended(_ song: Song) async {
        recommended.removeAll { $0.id == song.id }
        guard let client = session.client,
              (try? await client.addToPlaylist(playlistId, songIds: [song.id])) != nil
        else { return toast(t("Non è stato possibile salvare")) }
        toast(t("Aggiunto a %@", playlist?.name ?? placeholderName))
        await load()
        await library.refresh()
    }

    /// Ricompone la playlist dai dati salvati insieme ai file scaricati.
    private func localPlaylist() -> Playlist? {
        let tracks = downloads.songs(inCollection: playlistId)
        guard !tracks.isEmpty else { return nil }
        let record = downloads.collections.first { $0.id == playlistId }
        return Playlist(
            id: playlistId,
            name: record?.title ?? placeholderName,
            comment: nil,
            owner: session.username,
            songCount: tracks.count,
            duration: tracks.reduce(0) { $0 + ($1.duration ?? 0) },
            created: nil,
            changed: nil,
            coverArt: record?.coverArt,
            public: nil,
            entry: tracks
        )
    }

    /// Rimuove il brano usando la sua posizione reale nella playlist,
    /// non quella nella lista ordinata o filtrata che si sta guardando.
    private func remove(_ song: Song) async {
        guard let index = allTracks.firstIndex(where: { $0.id == song.id }) else { return }
        await remove(at: [index])
    }

    /// Le righe scelte sul Mac, contate nella lista a schermo.
    private func remove(rows: [Int]) async {
        let indices: [Int]
        if filter.isEmpty && sort == .custom && !isDescending {
            indices = rows.filter { allTracks.indices.contains($0) }.sorted()
        } else {
            let shown = tracks
            var targets: [Int] = []
            for r in rows where shown.indices.contains(r) {
                let targetSong = shown[r]
                let occurrence = shown[..<r].filter { $0.id == targetSong.id }.count
                var count = 0
                for (idx, s) in allTracks.enumerated() where s.id == targetSong.id {
                    if count == occurrence {
                        targets.append(idx)
                        break
                    }
                    count += 1
                }
            }
            indices = targets.sorted()
        }
        await remove(at: indices)
        DesktopSelection.shared.clear()
    }

    private func remove(at indices: [Int]) async {
        guard let client = session.client, !indices.isEmpty else { return }
        let before = allTracks
        guard (try? await client.removeFromPlaylist(playlistId, indices: indices)) != nil else {
            return toast(t("Non è stato possibile salvare"))
        }
        // Annulla riscrive l'elenco di prima: il brano torna al suo posto
        toast(t("Rimosso da %@", playlist?.name ?? placeholderName)) {
            Task {
                try? await client.reorderPlaylist(playlistId, songIds: before.map(\.id), previousCount: before.count - indices.count)
                await load()
            }
        }
        await load()
    }

    // MARK: Caricamento

    private func load() async {
        if connectivity.isOffline, let local = localPlaylist() {
            playlist = local
            return
        }
        guard let client = session.client else { return }
        let fresh = try? await client.playlist(id: playlistId)
        playlist = fresh ?? localPlaylist()
        // solo con l'elenco del server: quello del telefono può essere a metà
        if fresh != nil { downloads.resync(collectionId: playlistId, songs: allTracks) }
        if session.isRuscello, isOwn, !allTracks.isEmpty, recommended.isEmpty, !isLoadingRecommended {
            Task { await loadRecommended(page: 0) }
        }

        // La tinta viene dalla copertina della playlist o, in mancanza, dal primo brano.
        let key = playlist?.coverArt ?? allTracks.first?.coverArt
        if let cached = DominantColorCache.shared.cached(for: key) {
            tint = cached
        } else if let resolved = await DominantColorCache.shared.resolve(
            key: key,
            url: client.coverArtURL(key, size: 120)
        ) {
            tint = resolved
        }
    }
}

/// Pillola con icona e testo della fila di comandi della playlist.
struct CommandChip: View {

    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(Typography.system(13, .semibold))
                Text(t(title))
                    .font(Typography.button)
            }
            .foregroundStyle(Theme.Color.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Capsule().fill(Theme.Color.surfaceHighlight))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.96))
    }
}

/// Copertina composta dalle prime quattro copertine dei brani,
/// per le playlist a cui il server non associa un'immagine.
struct PlaylistMosaic: View {

    let songs: [Song]
    let size: CGFloat

    var body: some View {
        let covers = uniqueCovers

        Group {
            if covers.isEmpty {
                ZStack {
                    Theme.Color.artworkPlaceholder
                    Image(systemName: "music.note.list")
                        .font(Typography.system(size * 0.3))
                        .foregroundStyle(Theme.Color.textTertiary)
                }
            } else if covers.count < 4 {
                Artwork(coverArt: covers[0], size: size)
            } else {
                LazyVGrid(
                    columns: [GridItem(.fixed(size / 2), spacing: 0), GridItem(.fixed(size / 2), spacing: 0)],
                    spacing: 0
                ) {
                    ForEach(covers.prefix(4), id: \.self) { cover in
                        Artwork(coverArt: cover, size: size / 2, cornerRadius: 0)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.artworkRadius, style: .continuous))
    }

    /// Copertine distinte: un mosaico di quattro volte la stessa immagine non aiuta.
    private var uniqueCovers: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for song in songs {
            guard let cover = song.coverArt, !cover.isEmpty, seen.insert(cover).inserted else { continue }
            result.append(cover)
            if result.count == 4 { break }
        }
        return result
    }
}

/// Menu contestuale della playlist, aperto dai tre puntini della riga di comandi.
struct PlaylistActionSheet: View {

    @Environment(\.sheetDismiss) private var dismiss

    let name: String
    let owner: String
    let coverArt: String?
    let onAdd: () -> Void
    let onEdit: () -> Void
    let onDetails: () -> Void
    let onDownload: () -> Void
    let downloadState: DownloadState
    let onDelete: () -> Void
    /// Solo le playlist proprie si modificano o si eliminano.
    var isOwn = true
    var shareURL: URL? = nil

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Artwork(coverArt: coverArt, size: 52, placeholderSymbol: "music.note.list")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name)
                                .font(Typography.system(16, .bold))
                                .foregroundStyle(Theme.Color.textPrimary)
                                .lineLimit(2)
                            Text(owner)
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
                        symbol: downloadState == .completed ? "arrow.down.circle.fill" : "arrow.down.circle",
                        title: downloadState == .completed ? "Rimuovi il download" : "Scarica",
                        tint: downloadState == .completed ? Theme.Color.accent : Theme.Color.textPrimary
                    ) {
                        onDownload()
                        dismiss()
                    }

                    if isOwn {
                        ActionRow(symbol: "plus", title: "Aggiungi brani") {
                            dismiss()
                            onAdd()
                        }

                        ActionRow(symbol: "line.3.horizontal", title: "Modifica") {
                            dismiss()
                            onEdit()
                        }

                        ActionRow(symbol: "pencil", title: "Nome e dettagli") {
                            dismiss()
                            onDetails()
                        }

                        ActionRow(symbol: "trash", title: "Elimina playlist") {
                            dismiss()
                            onDelete()
                        }
                    }

                    ShareRow(url: shareURL, title: name)
                }
                .padding(.bottom, 32)
            }
        }
    }
}

private extension View {
    /// "Rimuovi da questa playlist" con la pressione lunga, solo sul telefono: sul Mac
    /// il menu di sistema si sommava a quello dell'app, e la voce sta in quello.
    @ViewBuilder
    func phoneRemoveMenu(_ isOwn: Bool, remove: @escaping () -> Void) -> some View {
        if Platform.isDesktop {
            self
        } else {
            contextMenu {
                if isOwn {
                    Button(role: .destructive, action: remove) {
                        Label("Rimuovi da questa playlist", systemImage: "minus.circle")
                    }
                }
            }
        }
    }
}
