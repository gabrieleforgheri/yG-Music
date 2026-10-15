import SwiftUI

/// "Informazioni" in fondo alla pagina di un artista, come Spotify: la prima
/// foto della galleria, gli ascoltatori mensili e l'inizio della biografia.
/// Un tocco apre la scheda con tutta la galleria e tutta la biografia.
struct ArtistAboutCard: View {

    let stats: ArtistStats
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Informazioni")
                    .font(Typography.sectionHeader)
                    .foregroundStyle(Theme.Color.textPrimary)

                VStack(alignment: .leading, spacing: 0) {
                    if let photo = stats.photos.first {
                        // il riquadro dà la misura, la foto ci sta sopra: una foto più larga di 4:3
                        // in `fill` allargherebbe la pagina oltre il pannello (taglio a sinistra sul Mac)
                        Color.clear
                            .aspectRatio(4 / 3, contentMode: .fit)
                            .overlay {
                                AsyncImage(url: photo) { image in
                                    image.resizable().aspectRatio(contentMode: .fill)
                                } placeholder: {
                                    Theme.Color.surfaceHighlight
                                }
                            }
                            .clipped()
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if let listeners = stats.listeners {
                            Text(t("%@ ascoltatori mensili", listeners.formatted(.number)))
                                .font(Typography.system(16, .bold))
                                .foregroundStyle(Theme.Color.textPrimary)
                        }
                        if let bio = stats.bio, !bio.isEmpty {
                            Text(bio)
                                .font(Typography.subtitle)
                                .foregroundStyle(Theme.Color.textSecondary)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Theme.Color.surfaceHighlight)
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius, style: .continuous))
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
    }
}

/// La scheda delle informazioni: galleria che scorre di lato, ascoltatori, biografia intera.
struct ArtistAboutSheet: View {

    let name: String
    let stats: ArtistStats

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(name)
                        .font(Typography.system(20, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .padding(.horizontal, 20)

                    if !stats.photos.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 8) {
                                ForEach(stats.photos, id: \.self) { url in
                                    AsyncImage(url: url) { image in
                                        image.resizable().aspectRatio(contentMode: .fill)
                                    } placeholder: {
                                        Theme.Color.surfaceHighlight
                                    }
                                    .frame(width: UIScreen.main.bounds.width * 0.8, height: UIScreen.main.bounds.width * 0.8)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                            .scrollTargetLayout()
                            .padding(.horizontal, 20)
                        }
                        .scrollTargetBehavior(.viewAligned)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        if let listeners = stats.listeners {
                            Text(t("%@ ascoltatori mensili", listeners.formatted(.number)))
                                .font(Typography.system(16, .bold))
                                .foregroundStyle(Theme.Color.textPrimary)
                        }
                        if let bio = stats.bio {
                            Text(bio)
                                .font(Typography.subtitle)
                                .foregroundStyle(Theme.Color.textSecondary)
                                .lineSpacing(3)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
    }
}

/// Discografia completa, con i filtri Album / Singoli e EP / Compilation.
struct ArtistDiscographyView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigator: Navigator
    @Environment(\.dismiss) private var dismiss

    let artistId: String
    let artistName: String

    @State private var albums: [Album] = []
    @State private var filter: Album.ReleaseGroup?

    private var groups: [(Album.ReleaseGroup, String)] {
        [(.album, "Album"), (.single, "Singoli e EP"), (.compilation, "Compilation")]
            .filter { group in albums.contains { $0.releaseGroup == group.0 } }
    }

    private var shown: [Album] {
        guard let filter else { return albums }
        return albums.filter { $0.releaseGroup == filter }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if groups.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(groups, id: \.1) { group, label in
                                FilterChip(title: t(label), isSelected: filter == group) {
                                    withAnimation(Theme.Motion.control) { filter = filter == group ? nil : group }
                                }
                            }
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                    }
                }

                LazyVStack(spacing: 0) {
                    ForEach(shown) { album in
                        NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                            HStack(spacing: 12) {
                                Artwork(coverArt: album.coverArt, size: 64)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(album.name)
                                        .font(Typography.rowTitle)
                                        .foregroundStyle(Theme.Color.textPrimary)
                                        .lineLimit(2)
                                    Text(subtitle(album))
                                        .font(Typography.subtitle)
                                        .foregroundStyle(Theme.Color.textSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.hand)
                        .collectionContextMenu(.album(album), in: navigator)
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, MainTabView.bottomContentInset)
        }
        .background(Theme.Color.base.ignoresSafeArea())
        .navigationTitle(t("Discografia"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .task {
            guard albums.isEmpty, let client = session.client else { return }
            albums = ((try? await client.artist(id: artistId).albums) ?? []).sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        }
    }

    private func subtitle(_ album: Album) -> String {
        let kind: String
        switch album.releaseGroup {
        case .album: kind = t("Album")
        case .single: kind = t("Singolo")
        case .compilation: kind = t("Compilation")
        }
        return [album.year.map(String.init), kind].compactMap { $0 }.joined(separator: " • ")
    }
}
