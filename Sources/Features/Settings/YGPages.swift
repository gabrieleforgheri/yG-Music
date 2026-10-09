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
                        .buttonStyle(.plain)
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
                            onMenu: { songMenuTarget = item.song }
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
