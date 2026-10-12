import SwiftUI

/// Statistiche di ascolto, nello stile a riquadri dell'originale: due colonne di
/// schede con l'etichetta piccola in alto e il dato grande sotto.
struct ListeningStatsView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var connectivity: Connectivity

    @State private var mostPlayed: [Album] = []
    @State private var topArtists: [Artist] = []
    @State private var isLoading = true

    /// Artista più ascoltato, ricavato dagli album con più riproduzioni.
    private var topArtistName: String? {
        var totals: [String: Int] = [:]
        for album in mostPlayed {
            guard let artist = album.artist, !artist.isEmpty else { continue }
            totals[artist, default: 0] += album.playCount ?? 1
        }
        return totals.max { $0.value < $1.value }?.key
    }

    private var totalPlays: Int {
        mostPlayed.reduce(0) { $0 + ($1.playCount ?? 0) }
    }

    /// Minuti ascoltati stimati dalle riproduzioni contate dal server.
    private var estimatedMinutes: Int {
        mostPlayed.reduce(0) { total, album in
            let plays = album.playCount ?? 0
            let duration = album.duration ?? 0
            return total + plays * duration / 60
        }
    }

    var body: some View {
        // su Ruscello le statistiche vere del server, non quelle ricavate dagli album
        if session.isRuscello, !connectivity.isOffline { YGStatsView() } else { local }
    }

    private var local: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            if connectivity.isOffline {
                // Senza server i conteggi non ci sono: mostrarli a zero sarebbe falso.
                EmptyStateView(
                    symbol: "wifi.slash",
                    title: "Statistiche non disponibili",
                    message: "Le statistiche vengono dal tuo server. Torna quando sei di nuovo in linea."
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Text("Dalla tua libreria")
                            .font(Typography.system(26, .bold))
                            .foregroundStyle(Theme.Color.textPrimary)
                            .padding(.top, 6)

                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 12) {
                                StatTile(label: t("Minuti ascoltati"), value: "\(estimatedMinutes)")
                                StatTile(
                                    label: t("Artista più ascoltato"),
                                    value: topArtistName ?? "—",
                                    artwork: topArtists.first.map { StatTile.TileImage.artist($0.id) }
                                )
                            }
                            VStack(spacing: 12) {
                                StatTile(label: t("Riproduzioni"), value: "\(totalPlays)")
                                StatTile(
                                    label: t("Album più ascoltato"),
                                    value: mostPlayed.first?.name ?? "—",
                                    artwork: mostPlayed.first?.coverArt.map { StatTile.TileImage.cover($0) }
                                )
                            }
                        }

                        HStack(spacing: 12) {
                            StatTile(label: t("Brani preferiti"), value: "\(library.likedSongs.count)", isCompact: true)
                            StatTile(label: t("Artisti seguiti"), value: "\(library.followedArtists.count)", isCompact: true)
                        }

                        if !mostPlayed.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Album più ascoltati")
                                    .font(Typography.sectionHeader)
                                    .foregroundStyle(Theme.Color.textPrimary)

                                ForEach(Array(mostPlayed.prefix(10).enumerated()), id: \.element.id) { index, album in
                                    NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                                        HStack(spacing: 12) {
                                            Text("\(index + 1)")
                                                .font(Typography.system(15, .bold))
                                                .foregroundStyle(Theme.Color.textSecondary)
                                                .frame(width: 18)
                                                .monospacedDigit()
                                            Artwork(coverArt: album.coverArt, size: Theme.Metric.rowArtwork)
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
                                        .padding(.vertical, Theme.Metric.rowVerticalPadding)
                                    }
                                    .buttonStyle(.hand)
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
                    .padding(.bottom, MainTabView.bottomContentInset)
                }
            }
        }
        .navigationTitle(t("Statistiche di ascolto"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task {
            guard !connectivity.isOffline else {
                isLoading = false
                return
            }
            async let albums = try? session.client?.albumList(type: "frequent", size: 30)
            async let starred = try? session.client?.starred()
            mostPlayed = (await albums ?? nil) ?? []
            topArtists = (await starred ?? nil)?.artists ?? []
            isLoading = false
        }
    }
}

/// Riquadro di una statistica: etichetta piccola in alto, dato grande sotto e,
/// quando c'è, l'immagine che lo rappresenta.
struct StatTile: View {

    /// Immagine mostrata dentro il riquadro, quando la statistica ne ha una.
    enum TileImage {
        case cover(String)
        case artist(String)
    }

    let label: String
    let value: String
    var artwork: TileImage?
    var isCompact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t(label))
                .font(Typography.system(13))
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)

            Text(t(value))
                .font(Typography.system(isCompact ? 24 : 22, .bold))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let artwork {
                switch artwork {
                case .cover(let coverArt):
                    Artwork(coverArt: coverArt, size: tileArtworkSize)
                case .artist(let artistId):
                    ArtistAvatar(artistId: artistId, size: tileArtworkSize)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.Color.surface))
    }

    private var tileArtworkSize: CGFloat {
        // sul Mac la colonna è larga quanto si vuole: l'immagine resta a misura di card
        Platform.isDesktop ? 146 : (UIScreen.main.bounds.width - Theme.Metric.screenPadding * 2 - 12) / 2 - 28
    }
}

/// Elenco dei contenuti scaricati, raggiungibile dal pannello del profilo.
struct DownloadsView: View {

    @EnvironmentObject private var downloads: DownloadManager
    /// Sul Mac, la raccolta di cui il tasto destro ha chiesto il menu.
    @State private var menuTarget: DownloadedCollection?

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(downloads.collections) { collection in
                        let state = downloads.state(forCollection: collection.id)
                        HStack(spacing: 0) {
                            NavigationLink(value: route(for: collection)) {
                                ResultRow(
                                    coverArt: collection.coverArt,
                                    title: collection.title,
                                    subtitle: "\(t(collection.kind.label)) • " + (state == .completed
                                        ? tCount(collection.songIds.count, one: "1 brano", many: "%lld brani")
                                        : t("%lld di %lld brani", Int((downloads.fraction(forCollection: collection.id) * Double(collection.songIds.count)).rounded()), collection.songIds.count)),
                                    placeholderSymbol: collection.kind == .album ? "music.note" : "music.note.list"
                                )
                            }
                            .buttonStyle(.hand)
                            // in corso: l'anello, e un tocco annulla; a metà: un tocco riprende
                            if state != .completed {
                                DownloadButton(state: state) { downloads.toggle(collection, songs: []) }
                                    .padding(.trailing, Theme.Metric.screenPadding)
                            }
                        }
                        .onRightClick { menuTarget = collection }
                        .phoneOnly {
                            $0.contextMenu {
                                Button(role: .destructive) {
                                    downloads.remove(collectionId: collection.id)
                                } label: {
                                    Label("Rimuovi il download", systemImage: "trash")
                                }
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
        .slideUpSheet(item: $menuTarget, heightRatio: 0.3) { collection in
            ActionRow(symbol: "trash", title: "Rimuovi il download") {
                downloads.remove(collectionId: collection.id)
                menuTarget = nil
            }
            .padding(.vertical, 4)
        }
        .navigationTitle(t("Scaricati"))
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
