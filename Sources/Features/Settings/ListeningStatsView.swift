import SwiftUI

/// Statistiche di ascolto ricavate dai conteggi che tiene il server.
struct ListeningStatsView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager

    @State private var mostPlayed: [Album] = []
    @State private var isLoading = true

    /// Artisti più presenti fra gli album più ascoltati.
    private var topArtists: [(name: String, plays: Int)] {
        var totals: [String: Int] = [:]
        for album in mostPlayed {
            guard let artist = album.artist, !artist.isEmpty else { continue }
            totals[artist, default: 0] += album.playCount ?? 1
        }
        return totals
            .sorted { $0.value > $1.value }
            .prefix(5)
            .map { (name: $0.key, plays: $0.value) }
    }

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    HStack(spacing: 12) {
                        statTile(value: "\(library.likedSongs.count)", label: "Brani preferiti")
                        statTile(value: "\(library.savedAlbums.count)", label: "Album salvati")
                    }
                    HStack(spacing: 12) {
                        statTile(value: "\(library.followedArtists.count)", label: "Artisti seguiti")
                        statTile(value: "\(downloads.downloadedSongIds.count)", label: "Brani scaricati")
                    }

                    if !topArtists.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("I tuoi artisti più ascoltati")
                                .font(Typography.sectionHeader)
                                .foregroundStyle(Theme.Color.textPrimary)

                            ForEach(Array(topArtists.enumerated()), id: \.element.name) { index, entry in
                                HStack(spacing: 14) {
                                    Text("\(index + 1)")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(Theme.Color.textSecondary)
                                        .frame(width: 20)
                                    Text(entry.name)
                                        .font(Typography.rowTitle)
                                        .foregroundStyle(Theme.Color.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(entry.plays == 1 ? "1 ascolto" : "\(entry.plays) ascolti")
                                        .font(Typography.subtitle)
                                        .foregroundStyle(Theme.Color.textSecondary)
                                }
                                .frame(height: 40)
                            }
                        }
                    }

                    if !mostPlayed.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Album più ascoltati")
                                .font(Typography.sectionHeader)
                                .foregroundStyle(Theme.Color.textPrimary)

                            ForEach(mostPlayed.prefix(10)) { album in
                                NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                                    HStack(spacing: 12) {
                                        Artwork(coverArt: album.coverArt, size: 48)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(album.name)
                                                .font(Typography.rowTitle)
                                                .foregroundStyle(Theme.Color.textPrimary)
                                                .lineLimit(1)
                                            Text(album.artist ?? "")
                                                .font(Typography.subtitle)
                                                .foregroundStyle(Theme.Color.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 8)
                                        if let plays = album.playCount, plays > 0 {
                                            Text("\(plays)")
                                                .font(Typography.subtitle)
                                                .foregroundStyle(Theme.Color.textSecondary)
                                                .monospacedDigit()
                                        }
                                    }
                                    .padding(.vertical, 5)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if isLoading {
                        ProgressView()
                            .tint(Theme.Color.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 30)
                    }
                }
                .padding(.horizontal, Theme.Metric.screenPadding)
                .padding(.top, 12)
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .navigationTitle("Statistiche di ascolto")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task {
            mostPlayed = (try? await session.client?.albumList(type: "frequent", size: 30)) ?? []
            isLoading = false
        }
    }

    private func statTile(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.Color.textPrimary)
            Text(label)
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.Color.surface))
    }
}

/// Elenco dei contenuti scaricati, raggiungibile dal pannello del profilo.
struct DownloadsView: View {

    @EnvironmentObject private var downloads: DownloadManager

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(downloads.collections) { collection in
                        NavigationLink(value: route(for: collection)) {
                            ResultRow(
                                coverArt: collection.coverArt,
                                title: collection.title,
                                subtitle: "\(collection.kind.label) • \(collection.songIds.count) brani",
                                placeholderSymbol: collection.kind == .album ? "music.note" : "music.note.list"
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                downloads.remove(collectionId: collection.id)
                            } label: {
                                Label("Rimuovi il download", systemImage: "trash")
                            }
                        }
                    }

                    if downloads.collections.isEmpty {
                        EmptyStateView(
                            symbol: "arrow.down.circle",
                            title: "Nessun contenuto scaricato",
                            message: "Tocca la freccia in una pagina album o playlist per averla anche senza rete."
                        )
                        .padding(.top, 80)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .navigationTitle("Scaricati")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private func route(for collection: DownloadedCollection) -> Route {
        switch collection.kind {
        case .album: return .album(id: collection.id, title: collection.title)
        case .playlist: return .playlist(id: collection.id, name: collection.title)
        case .liked: return .likedSongs
        }
    }
}
