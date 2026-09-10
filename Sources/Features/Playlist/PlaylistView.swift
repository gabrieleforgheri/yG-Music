import SwiftUI

/// Pagina di una playlist: copertina, nome, autore, riga di azioni e lista brani.
/// Rispetto all'album cambiano la copertina (mosaico se il server non ne ha una)
/// e la possibilità di rimuovere brani.
struct PlaylistView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss

    let playlistId: String
    let placeholderName: String

    @State private var playlist: Playlist?
    @State private var tint: Color = Theme.Color.artworkPlaceholder
    @State private var scrollOffset: CGFloat = 0
    @State private var songMenuTarget: Song?
    @State private var isRenaming = false
    @State private var isConfirmingDelete = false
    @State private var draftName = ""
    @State private var searchText = ""
    @State private var isSearchVisible = false

    private let artworkSize: CGFloat = 200

    private var tracks: [Song] {
        let all = playlist?.tracks ?? []
        guard !searchText.isEmpty else { return all }
        return all.filter {
            $0.title.localizedCaseInsensitiveContains(searchText)
                || ($0.artist ?? "").localizedCaseInsensitiveContains(searchText)
        }
    }

    private var isPlayingThisPlaylist: Bool {
        player.isPlaying && player.context.kind == .playlist && player.context.id == playlistId
    }

    var body: some View {
        ZStack(alignment: .top) {
            DetailBackground(tint: tint, scrollOffset: scrollOffset)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    artworkHeader
                    titleBlock
                    actionRow

                    if isSearchVisible {
                        inlineSearchField
                    }

                    trackList
                }
                .padding(.bottom, MainTabView.bottomContentInset)
                .background(ScrollOffsetReader(offset: $scrollOffset))
            }
            .coordinateSpace(name: ScrollOffsetReader.space)

            CollapsingNavBar(
                title: playlist?.name ?? placeholderName,
                progress: min(1, max(0, (scrollOffset - artworkSize * 0.55) / 60)),
                tint: tint,
                onBack: { dismiss() },
                trailing: {
                    Menu {
                        Button {
                            draftName = playlist?.name ?? placeholderName
                            isRenaming = true
                        } label: {
                            Label("Rinomina", systemImage: "pencil")
                        }
                        Button {
                            withAnimation(Theme.Motion.control) { isSearchVisible.toggle() }
                        } label: {
                            Label("Cerca nella playlist", systemImage: "magnifyingglass")
                        }
                        Button(role: .destructive) {
                            isConfirmingDelete = true
                        } label: {
                            Label("Elimina playlist", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.Color.textPrimary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Altre opzioni per la playlist")
                }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .sheet(item: $songMenuTarget) { SongActionSheet(song: $0) }
        .alert("Rinomina playlist", isPresented: $isRenaming) {
            TextField("Nome", text: $draftName)
            Button("Annulla", role: .cancel) {}
            Button("Salva") {
                let name = draftName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                Task {
                    await library.renamePlaylist(playlistId, to: name)
                    await load()
                }
            }
        }
        .alert("Eliminare la playlist?", isPresented: $isConfirmingDelete) {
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

    // MARK: Intestazione

    private var artworkHeader: some View {
        let shrink = min(1, max(0, scrollOffset / (artworkSize * 1.2)))
        let size = artworkSize * (1 - shrink * 0.35)

        return Group {
            if playlist?.coverArt != nil {
                Artwork(coverArt: playlist?.coverArt, size: size)
            } else {
                PlaylistMosaic(songs: playlist?.tracks ?? [], size: size)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
        .opacity(1 - shrink)
        .frame(maxWidth: .infinity)
        .frame(height: artworkSize)
        .padding(.top, 96)
        .padding(.bottom, 18)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(playlist?.name ?? placeholderName)
                .font(Typography.display)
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
                ProfileAvatar(name: playlist?.owner ?? session.username, size: 22)
                Text(playlist?.owner ?? session.username)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
            }

            Text(metadataLine)
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 14)
    }

    private var metadataLine: String {
        var parts: [String] = []
        let count = playlist?.songCount ?? 0
        parts.append(count == 1 ? "1 brano" : "\(count) brani")
        if let duration = playlist?.duration, duration > 0 {
            parts.append(AlbumView.formatTotalDuration(duration))
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Azioni

    private var actionRow: some View {
        HStack(spacing: 20) {
            Button {
                withAnimation(Theme.Motion.control) { isSearchVisible.toggle() }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Cerca nella playlist")

            DownloadButton(state: downloads.state(forCollection: playlistId)) {
                downloads.toggle(collectionId: playlistId, songs: playlist?.tracks ?? [])
            }

            Button {
                draftName = playlist?.name ?? placeholderName
                isRenaming = true
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Rinomina la playlist")

            Spacer()

            Button {
                player.shuffleEnabled.toggle()
                if player.shuffleEnabled, !tracks.isEmpty {
                    player.playShuffled(songs: tracks, context: context)
                }
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 22))
                    .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            PrimaryPlayButton(isPlaying: isPlayingThisPlaylist) {
                if isPlayingThisPlaylist {
                    player.pause()
                } else {
                    player.play(songs: tracks, startAt: 0, context: context)
                }
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 16)
    }

    private var context: PlaybackContext {
        PlaybackContext(kind: .playlist, title: playlist?.name ?? placeholderName, id: playlistId)
    }

    private var inlineSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundStyle(Theme.Color.textSecondary)
            TextField(
                "",
                text: $searchText,
                prompt: Text("Cerca nella playlist").foregroundStyle(Theme.Color.textSecondary)
            )
            .font(Typography.subtitle)
            .foregroundStyle(Theme.Color.textPrimary)
            .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .accessibilityLabel("Cancella")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.Color.field))
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 12)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: Brani

    private var trackList: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, song in
                SongRow(
                    song: song,
                    isCurrent: player.currentSong?.id == song.id,
                    onTap: { player.play(songs: tracks, startAt: index, context: context) },
                    onMenu: { songMenuTarget = song }
                )
                .padding(.horizontal, Theme.Metric.screenPadding)
                .contextMenu {
                    Button(role: .destructive) {
                        Task { await remove(at: index) }
                    } label: {
                        Label("Rimuovi da questa playlist", systemImage: "minus.circle")
                    }
                }
            }

            if tracks.isEmpty {
                EmptyStateView(
                    symbol: searchText.isEmpty ? "music.note.list" : "magnifyingglass",
                    title: searchText.isEmpty ? "Questa playlist è vuota" : "Nessun brano trovato",
                    message: searchText.isEmpty
                        ? "Aggiungi brani dal menu dei tre puntini."
                        : nil
                )
                .padding(.top, 50)
            }
        }
    }

    private func remove(at index: Int) async {
        guard let client = session.client, searchText.isEmpty else { return }
        try? await client.removeFromPlaylist(playlistId, indices: [index])
        await load()
    }

    // MARK: Caricamento

    private func load() async {
        guard let client = session.client else { return }
        playlist = try? await client.playlist(id: playlistId)
        downloads.restoreState(forCollection: playlistId, songs: playlist?.tracks ?? [])

        // La tinta viene dalla copertina della playlist o, in mancanza, dal primo brano.
        let key = playlist?.coverArt ?? playlist?.tracks.first?.coverArt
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
                        .font(.system(size: size * 0.3))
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
