import SwiftUI

/// "Salvato in": elenca le playlist che contengono il brano e permette di
/// aggiungerlo alle altre o di crearne una nuova.
///
/// È la schermata che nell'originale si apre toccando il segno di spunta di un
/// brano già salvato.
struct SavedInSheet: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.sheetDismiss) private var dismiss

    let song: Song

    /// Identificativi delle playlist che contengono già il brano.
    @State private var containing: Set<String> = []
    @State private var isLoading = true
    @State private var isCreating = false
    @State private var newName = ""

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                header

                ScrollView {
                    LazyVStack(spacing: 0) {
                        likedRow

                        ForEach(library.playlists) { playlist in
                            playlistRow(playlist)
                        }

                        if isLoading {
                            ProgressView()
                                .tint(Theme.Color.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .task { await loadContainingPlaylists() }
        .appAlert("Nuova playlist", isPresented: $isCreating) {
            TextField("Nome della playlist", text: $newName)
            Button("Annulla", role: .cancel) { newName = "" }
            Button("Crea") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                newName = ""
                guard !name.isEmpty else { return }
                Task {
                    await library.createPlaylist(named: name, songIds: [song.id])
                    await loadContainingPlaylists()
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Text("Salvato in")
                .font(Typography.system(22, .bold))
                .foregroundStyle(Theme.Color.textPrimary)

            Spacer(minLength: 8)

            Button("Nuova playlist") { isCreating = true }
                .font(Typography.system(15, .bold))
                .foregroundStyle(Theme.Color.accent)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 12)
        .padding(.bottom, 14)
    }

    /// I brani preferiti sono la prima voce, come nell'originale.
    private var likedRow: some View {
        Button {
            library.toggleLike(song: song)
        } label: {
            HStack(spacing: 12) {
                LikedSongsTile(size: Theme.Metric.rowArtwork)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Brani che ti piacciono")
                        .font(Typography.rowTitle)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                    Text(tCount(library.likedSongs.count, one: "1 brano", many: "%lld brani"))
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                Spacer(minLength: 8)
                mark(isOn: library.isLiked(song))
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.vertical, Theme.Metric.rowVerticalPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
    }

    private func playlistRow(_ playlist: Playlist) -> some View {
        Button {
            toggle(playlist)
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
                mark(isOn: containing.contains(playlist.id))
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.vertical, Theme.Metric.rowVerticalPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
    }

    /// Spunta d'accento se il brano è dentro, più cerchiato se va aggiunto.
    private func mark(isOn: Bool) -> some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "plus.circle")
            .font(Typography.system(22))
            .foregroundStyle(isOn ? Theme.Color.accent : Theme.Color.textSecondary)
    }

    private func toggle(_ playlist: Playlist) {
        guard let client = session.client else { return }
        let wasInside = containing.contains(playlist.id)

        if wasInside {
            containing.remove(playlist.id)
        } else {
            containing.insert(playlist.id)
        }

        Task {
            do {
                if wasInside {
                    // Serve la posizione del brano: Subsonic rimuove per indice.
                    let full = try await client.playlist(id: playlist.id)
                    let indices = full.tracks.enumerated()
                        .filter { $0.element.id == song.id }
                        .map(\.offset)
                    guard !indices.isEmpty else { return }
                    try await client.removeFromPlaylist(playlist.id, indices: indices)
                } else {
                    try await client.addToPlaylist(playlist.id, songIds: [song.id])
                }
                await library.refresh()
            } catch {
                // Se il server rifiuta si torna allo stato precedente.
                if wasInside {
                    containing.insert(playlist.id)
                } else {
                    containing.remove(playlist.id)
                }
            }
        }
    }

    /// Scopre in quali playlist si trova già il brano.
    private func loadContainingPlaylists() async {
        guard let client = session.client else {
            isLoading = false
            return
        }
        isLoading = true
        defer { isLoading = false }

        await library.refresh()

        var found: Set<String> = []
        await withTaskGroup(of: String?.self) { group in
            for playlist in library.playlists {
                group.addTask {
                    guard let full = try? await client.playlist(id: playlist.id) else { return nil }
                    return full.tracks.contains { $0.id == song.id } ? playlist.id : nil
                }
            }
            for await id in group {
                if let id { found.insert(id) }
            }
        }
        containing = found
    }
}
