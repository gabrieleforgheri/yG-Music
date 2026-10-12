import SwiftUI

/// "Novità", come la campanella di Spotify: le ultime uscite degli artisti seguiti
/// (`/app/api/novita`). Il pallino resta finché c'è un'uscita più recente dell'ultima volta
/// che la pagina è stata aperta su questo telefono (webapp `lib/news.svelte.ts`).
@MainActor
final class NewsStore: ObservableObject {
    static let shared = NewsStore()

    @Published private(set) var albums: [Album] = []
    @Published private(set) var isLoaded = false
    @AppStorage("novitaViste") private var seen = ""

    private static func day(_ album: Album) -> String {
        guard let d = album.releaseDate, let year = d.year, let month = d.month, let day = d.day else { return "" }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    var hasNews: Bool { albums.contains { Self.day($0) > seen } }

    func load(_ ruscello: RuscelloClient?) async {
        guard let ruscello else { return }
        if let fresh = try? await ruscello.get("novita", as: [Album].self) { albums = fresh }
        isLoaded = true
    }

    func markSeen() {
        seen = albums.map(Self.day).max() ?? seen
        objectWillChange.send()
    }
}

struct WhatsNewView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigator: Navigator
    @ObservedObject private var news = NewsStore.shared

    private func meta(_ album: Album) -> String {
        let type: String
        switch album.releaseGroup {
        case .album: type = t("Album")
        case .single: type = t("Singolo")
        case .compilation: type = t("Compilation|tipo")
        }
        guard let date = album.releaseDate?.date else { return type }
        return type + " • " + date.formatted(.dateTime.day().month(.wide))
    }

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("Le ultime uscite degli artisti che segui.")
                        .font(Typography.system(13))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.bottom, 12)

                    ForEach(news.albums) { album in
                        NavigationLink(value: Route.album(id: album.id, title: album.name)) {
                            HStack(spacing: 14) {
                                Artwork(coverArt: album.coverArt, size: 72)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(album.name)
                                        .font(Typography.system(16, .semibold))
                                        .foregroundStyle(Theme.Color.textPrimary)
                                        .lineLimit(1)
                                    Text(album.artist ?? "")
                                        .font(Typography.system(13))
                                        .foregroundStyle(Theme.Color.textSecondary)
                                        .lineLimit(1)
                                    Text(meta(album))
                                        .font(Typography.system(13))
                                        .foregroundStyle(Theme.Color.textSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.hand)
                        .collectionContextMenu(.album(album), in: navigator)
                    }

                    if !news.isLoaded {
                        ProgressView().tint(Theme.Color.textSecondary).frame(maxWidth: .infinity).padding(.vertical, 48)
                    } else if news.albums.isEmpty {
                        EmptyStateView(
                            symbol: "bell",
                            title: "Niente di nuovo per ora",
                            message: "Segui degli artisti: quando esce qualcosa di loro lo trovi qui."
                        )
                        .padding(.top, 60)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .navigationTitle(t("Novità"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task {
            await news.load(session.ruscello)
            news.markSeen()
        }
    }
}

/// "Ascoltati di recente": su Ruscello i brani sentiti su ogni dispositivo
/// (`/app/api/ascoltati`), dal più recente, sotto Oggi, Ieri o la data. Un ascolto conta dopo
/// metà brano. Sugli altri server resta l'elenco degli album recenti.
struct RecentlyPlayedView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine

    private struct Item: Decodable {
        let at: Double
        let song: Song
        var date: Date { Date(timeIntervalSince1970: at / 1000) }
    }
    @State private var items: [Item]?
    @State private var failed = false
    @State private var songMenuTarget: Song?

    private func dayLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return t("Oggi") }
        if calendar.isDateInYesterday(date) { return t("Ieri") }
        let sameYear = calendar.isDate(date, equalTo: Date(), toGranularity: .year)
        let style = Date.FormatStyle().weekday(.wide).day().month(.wide)
        let text = date.formatted(sameYear ? style : style.year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    var body: some View {
        if !session.isRuscello {
            AlbumCollectionView(title: t("Ascoltati di recente"), listType: "recent", genre: nil)
        } else {
            history
        }
    }

    private var history: some View {
        let list = items ?? []
        let songs = list.map(\.song)
        return ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.offset) { index, item in
                        if index == 0 || !Calendar.current.isDate(item.date, inSameDayAs: list[index - 1].date) {
                            Text(dayLabel(item.date))
                                .font(Typography.system(16, .bold))
                                .foregroundStyle(Theme.Color.textPrimary)
                                .padding(.horizontal, Theme.Metric.screenPadding)
                                .padding(.top, 20)
                                .padding(.bottom, 8)
                        }
                        SongRow(
                            song: item.song,
                            isCurrent: player.currentSong?.id == item.song.id,
                            onTap: {
                                player.play(songs: songs, startAt: index, context: PlaybackContext(kind: .queue, title: t("Ascoltati di recente"), id: nil))
                            },
                            onMenu: { songMenuTarget = item.song },
                            select: SongSelect(list: "history", row: index, songs: { songs })
                        )
                        .padding(.horizontal, Theme.Metric.screenPadding)
                    }

                    if items == nil, !failed {
                        ProgressView().tint(Theme.Color.textSecondary).frame(maxWidth: .infinity).padding(.vertical, 48)
                    } else if failed {
                        EmptyStateView(symbol: "wifi.exclamationmark", title: "Non è stato possibile caricare", message: "Riprova fra poco.")
                            .padding(.top, 60)
                    } else if list.isEmpty {
                        EmptyStateView(
                            symbol: "clock.arrow.circlepath",
                            title: "Non hai ancora ascoltato niente",
                            message: "Un brano compare qui dopo metà ascolto."
                        )
                        .padding(.top, 60)
                    }
                }
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .navigationTitle(t("Ascoltati di recente"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .slideUpSheet(item: $songMenuTarget, heightRatio: 0.62) { SongActionSheet(song: $0) }
        .task {
            do {
                items = try await session.ruscello?.get("ascoltati", as: [Item].self) ?? []
            } catch {
                failed = true
            }
        }
    }
}

import Charts

/// Statistiche di ascolto su Ruscello: i numeri e le classifiche che il server tiene per
/// l'utente (`/app/api/statistiche`), gli stessi della webapp.
struct YGStatsView: View {

    @EnvironmentObject private var session: AppSession

    private struct Report: Decodable {
        struct Overview: Decodable { let listens: Int; let minutes: Int; let tracks: Int; let artists: Int; let albums: Int }
        struct Entry: Decodable, Identifiable {
            let id: String
            let name: String
            let sub: String?
            let subId: String?
            let cover: String?
            let listens: Int
            let rank: Int
        }
        struct Top: Decodable { let tracks: [Entry]; let artists: [Entry]; let albums: [Entry] }
        struct Pulse: Decodable {
            struct Point: Decodable { let label: String?; let key: String?; let listens: Int }
            let data: [Point]
        }
        let overview: Overview
        let top: Top
        let pulse: Pulse
    }

    private enum Kind: String, CaseIterable { case artists = "Artisti", tracks = "Brani", albums = "Album" }
    private static let ranges = [("7d", "7 giorni"), ("30d", "30 giorni"), ("365d", "1 anno"), ("all", "Sempre")]

    @State private var range = "30d"
    @State private var kind = Kind.artists
    @State private var report: Report?
    @State private var failed = false
    /// La barra toccata nel grafico: mostra periodo e ascolti.
    /// (Indice come testo: l'asse è a categorie, così le barre hanno la loro fascia.)
    @State private var selected: String?

    private var entries: [Report.Entry] {
        guard let top = report?.top else { return [] }
        switch kind {
        case .artists: return top.artists
        case .tracks: return top.tracks
        case .albums: return top.albums
        }
    }

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    chips(Self.ranges.map { ($0.0, $0.1) }, selected: range) { range = $0 }

                    if let report {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            StatTile(label: t("ascolti"), value: report.overview.listens.formatted(), isCompact: true)
                            StatTile(label: t("minuti"), value: report.overview.minutes.formatted(), isCompact: true)
                            StatTile(label: t("artisti"), value: report.overview.artists.formatted(), isCompact: true)
                            StatTile(label: t("brani"), value: report.overview.tracks.formatted(), isCompact: true)
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)

                        if report.pulse.data.count > 1 { pulse(report.pulse.data) }

                        chips(Kind.allCases.map { ($0.rawValue, $0.rawValue) }, selected: kind.rawValue) { kind = Kind(rawValue: $0) ?? .artists }

                        ForEach(entries) { entry in row(entry) }

                        if entries.isEmpty {
                            Text("Nessun ascolto in questo periodo.")
                                .font(Typography.system(14))
                                .foregroundStyle(Theme.Color.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 24)
                        }
                    } else if failed {
                        EmptyStateView(symbol: "wifi.exclamationmark", title: "Non è stato possibile caricare", message: "Riprova fra poco.")
                            .padding(.top, 60)
                    } else {
                        ProgressView().tint(Theme.Color.textSecondary).frame(maxWidth: .infinity).padding(.vertical, 48)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .navigationTitle(t("Statistiche di ascolto"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: range) {
            failed = false
            selected = nil
            do {
                report = try await session.ruscello?.get("statistiche", query: [URLQueryItem(name: "range", value: range)], as: Report.self)
            } catch {
                failed = true
            }
        }
    }

    private func chips(_ options: [(String, String)], selected: String, pick: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.0) { value, label in
                    FilterChip(title: label, isSelected: selected == value) { pick(value) }
                }
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
        }
    }

    /// Gli ascolti nel tempo: una sola serie, quindi un colore solo (l'accento del tema) e
    /// niente legenda; toccando una barra si leggono periodo e numero.
    private func pulse(_ data: [Report.Pulse.Point]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let point = selected.flatMap(Int.init).flatMap { data.indices.contains($0) ? data[$0] : nil }
            Text(point.map { "\($0.label ?? $0.key ?? "") · " + t("%lld ascolti", $0.listens) } ?? t("Ascolti nel periodo"))
                .font(Typography.system(13))
                .foregroundStyle(Theme.Color.textSecondary)
                .monospacedDigit()

            Chart(Array(data.enumerated()), id: \.offset) { index, item in
                BarMark(x: .value("Periodo", String(index)), y: .value("Ascolti", item.listens), width: .ratio(0.8))
                    .foregroundStyle(Theme.Color.accent.opacity(selected == nil || selected == String(index) ? 1 : 0.45))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
                    .accessibilityLabel(item.label ?? item.key ?? "")
                    .accessibilityValue(t("%lld ascolti", item.listens))
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) {
                    AxisGridLine().foregroundStyle(Theme.Color.divider)
                    AxisValueLabel().foregroundStyle(Theme.Color.textTertiary)
                }
            }
            .chartXSelection(value: $selected)
            .frame(height: 120)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
    }

    private func row(_ entry: Report.Entry) -> some View {
        let route: Route? = {
            switch kind {
            case .artists: return .artist(id: entry.id, name: entry.name)
            case .albums: return .album(id: entry.id, title: entry.name)
            case .tracks: return entry.subId.map { .artist(id: $0, name: entry.sub ?? "") }
            }
        }()
        let content = HStack(spacing: 12) {
            Text("\(entry.rank)")
                .font(Typography.system(15, .bold))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: 24)
                .monospacedDigit()
            Group {
                if let cover = entry.cover, let url = URL(string: cover) {
                    AsyncImage(url: url) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Theme.Color.artworkPlaceholder }
                        .frame(width: Theme.Metric.rowArtwork, height: Theme.Metric.rowArtwork)
                        .clipShape(kind == .artists ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 4)))
                } else if kind == .artists {
                    ArtistAvatar(artistId: entry.id, size: Theme.Metric.rowArtwork)
                } else {
                    Artwork(coverArt: nil, size: Theme.Metric.rowArtwork)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                if let sub = entry.sub {
                    Text(sub).font(Typography.subtitle).foregroundStyle(Theme.Color.textSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(t("%lld ascolti", entry.listens))
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, Theme.Metric.rowVerticalPadding)
        .contentShape(Rectangle())

        return Group {
            if let route {
                NavigationLink(value: route) { content }.buttonStyle(.hand)
            } else {
                content
            }
        }
    }
}

/// Tutto quello che è nascosto, e come riportarlo: i brani nascosti in un album o in una
/// playlist, i posticipati, quelli fuori dal profilo dei gusti e i consigli dello Smart
/// Shuffle tolti col "−" (webapp `HiddenSongs.svelte`).
struct HiddenSongsView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var hidden = HiddenStore.shared

    private func why(_ row: HiddenStore.Row) -> String {
        switch row.context {
        case "rimanda": return t("Posticipato")
        case "gusto", "gusto-playlist": return t("Escluso dal profilo dei gusti")
        case let context where context.hasPrefix("salta:"): return t("Nascosto in %@", row.where ?? "")
        case "liked": return t("Tolto dai consigli di %@", t("Brani che ti piacciono"))
        default: return t("Tolto dai consigli di %@", library.playlists.first { $0.id == row.context }?.name ?? "Playlist")
        }
    }

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(hidden.rows) { row in
                        HStack(spacing: 12) {
                            Artwork(coverArt: row.song?.coverArt, size: Theme.Metric.rowArtwork, placeholderSymbol: row.playlist != nil ? "music.note.list" : "music.note")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.song?.title ?? row.playlist?.name ?? "")
                                    .font(Typography.rowTitle)
                                    .foregroundStyle(Theme.Color.textPrimary)
                                    .lineLimit(1)
                                Text(((row.song?.artist).map { "\($0) • " } ?? "") + why(row))
                                    .font(Typography.subtitle)
                                    .foregroundStyle(Theme.Color.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Button(t(row.context.hasPrefix("gusto") ? "Includi" : "Mostra")) { hidden.restore(row) }
                                .font(Typography.system(13, .bold))
                                .foregroundStyle(Theme.Color.textPrimary)
                                .padding(.horizontal, 14)
                                .frame(height: 32)
                                .overlay(Capsule().stroke(Theme.Color.textSecondary, lineWidth: 1))
                                .buttonStyle(.hand)
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.vertical, Theme.Metric.rowVerticalPadding)
                    }

                    if hidden.isLoaded, hidden.rows.isEmpty {
                        Text("Qui compaiono i brani che nascondi, posticipi o escludi dal profilo dei gusti, e i consigli dello Smart Shuffle che togli col −.")
                            .font(Typography.system(14))
                            .foregroundStyle(Theme.Color.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(32)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .navigationTitle(t("Brani nascosti"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task { await hidden.load(session.ruscello) }
    }
}
