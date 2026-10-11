import SwiftUI

/// Il pannello a destra: In riproduzione, Coda o Testo.
struct DesktopPanel: View {

    let panel: DesktopLayout.Panel

    var body: some View {
        ZStack {
            Theme.Color.base
            switch panel {
            case .now: DesktopNowPanel()
            case .queue: QueueView()
            case .lyrics: DesktopLyricsPanel()
            }
        }
    }
}

/// Quello che serve attorno al brano in corso (tinta della copertina, testo,
/// artista): lo chiedono il pannello a destra, il testo e la vista allargata.
@MainActor
final class NowDetails: ObservableObject {

    @Published var tint: Color = Theme.Color.artworkPlaceholder
    @Published var lyrics: LyricsPayload.Lyric?
    /// Il server ha risposto per questo brano: prima non si può dire che il testo non c'è.
    @Published private(set) var lyricsKnown = false
    @Published var artist: Artist?
    @Published var artistInfo: ArtistInfo?
    /// Il Canvas di Spotify del brano, se ne ha uno e le impostazioni lo consentono.
    @Published var canvasURL: URL?
    private var songId: String?
    private var canvasSongId: String?

    private struct CanvasPayload: Decodable { let url: URL? }

    /// Come nel lettore del telefono: solo su Ruscello, per rete secondo le
    /// Impostazioni, mai con Riduci movimento.
    func loadCanvas(_ song: Song?, session: AppSession, connectivity: Connectivity, reduceMotion: Bool) async {
        guard canvasSongId != song?.id else { return }
        canvasSongId = song?.id
        canvasURL = nil
        let allowed = connectivity.isExpensive ? session.canvasCellular : session.canvasWifi
        guard let song, allowed, !reduceMotion, !connectivity.isOffline, let ruscello = session.ruscello else { return }
        let url = (try? await ruscello.get("brano/\(song.id)/canvas", as: CanvasPayload.self))?.url
        if canvasSongId == song.id { canvasURL = url }
    }

    func load(_ song: Song?, client: SubsonicClient?) async {
        guard let song, let client else { return }
        if songId != song.id {
            lyrics = nil
            lyricsKnown = false
            songId = song.id
        }
        if let cached = DominantColorCache.shared.cached(for: song.coverArt) {
            tint = cached
        } else if let resolved = await DominantColorCache.shared.resolve(
            key: song.coverArt, url: client.coverArtURL(song.coverArt, size: 160)
        ) {
            tint = resolved
        }
        let found = try? await client.lyrics(songId: song.id, artist: song.artist, title: song.title)
        // una richiesta annullata (pannello chiuso a metà) non cancella il testo già arrivato
        guard songId == song.id, !Task.isCancelled else { return }
        lyrics = found
        lyricsKnown = true

        guard let artistId = song.artistId, !artistId.isEmpty else {
            artist = nil
            artistInfo = nil
            return
        }
        guard artist?.id != artistId else { return }
        artist = try? await client.artist(id: artistId)
        artistInfo = try? await client.artistInfo(id: artistId)
        await ArtistImageCache.shared.load(artistId: artistId, client: client)
    }
}

/// Il pannello "In riproduzione" (la "Now playing view" di Spotify desktop,
/// webapp `NowPanel.svelte`): la sorgente, la copertina grande, il brano,
/// l'anteprima del testo, l'artista e il prossimo in coda.
struct DesktopNowPanel: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var layout = DesktopLayout.shared
    @StateObject private var details = NowDetails()
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var menuTarget: Song?
    @State private var savedInTarget: Song?
    /// Il primo fotogramma del Canvas è pronto: prende il posto della copertina.
    @State private var canvasOn = false

    var body: some View {
        if let song = player.currentSong {
            // col Canvas il video parte dal bordo in alto del pannello, sotto la testata
            // trasparente, e il titolo gli sta sopra (webapp `NowPanel.svelte`)
            ZStack(alignment: .top) {
                GeometryReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if let url = details.canvasURL {
                                CanvasView(url: url, isPlaying: player.isPlaying) {
                                    withAnimation(.easeInOut(duration: 0.4)) { canvasOn = true }
                                }
                                .id(url)
                                .frame(
                                    width: proxy.size.width,
                                    height: canvasOn ? min(proxy.size.width * 16 / 9, proxy.size.height * 0.8) : 1
                                )
                                .clipped()
                                .overlay {
                                    LinearGradient(
                                        stops: [
                                            .init(color: .black.opacity(0.45), location: 0),
                                            .init(color: .clear, location: 0.22),
                                            .init(color: .clear, location: 0.55),
                                            .init(color: .black.opacity(0.75), location: 1)
                                        ],
                                        startPoint: .top, endPoint: .bottom
                                    )
                                    .allowsHitTesting(false)
                                }
                                .overlay(alignment: .bottom) {
                                    if canvasOn { titleRow(song, size: 32).padding(16) }
                                }
                                .opacity(canvasOn ? 1 : 0)
                                .padding(.horizontal, -16)
                            }
                            if !canvasOn {
                                Artwork(coverArt: song.coverArt, size: proxy.size.width - 32, cornerRadius: 8)
                                titleRow(song)
                            }
                            if let lyrics = details.lyrics {
                                LyricsCard(lyric: lyrics, tint: details.tint, elapsed: player.elapsed) {
                                    layout.toggle(.lyrics)
                                }
                            }
                            DesktopArtistCard(details: details)
                            DesktopNextCard()
                        }
                        .padding(.horizontal, 16)
                        // 64 = la testata, che senza Canvas sta sopra la copertina
                        .padding(.top, canvasOn ? 0 : 64)
                        .padding(.bottom, 16)
                    }
                }
                header(song)
                    .shadow(color: .black.opacity(canvasOn ? 0.5 : 0), radius: 6, y: 1)
            }
            .task(id: song.id) { await details.load(song, client: session.client) }
            .task(id: song.id) {
                await details.loadCanvas(song, session: session, connectivity: connectivity, reduceMotion: reduceMotion)
            }
            .onChange(of: details.canvasURL) { _, _ in canvasOn = false }
            .onRightClick { menuTarget = song }
            .slideUpSheet(item: $menuTarget, heightRatio: 0.62) { SongActionSheet(song: $0) }
            .slideUpSheet(item: $savedInTarget, heightRatio: 0.62) { SavedInSheet(song: $0) }
        }
    }

    /// Come Spotify: chiudi il pannello, la sorgente, altro, allarga a tutta la finestra.
    private func header(_ song: Song) -> some View {
        HStack(spacing: 4) {
            DesktopBarButton(symbol: "sidebar.right", help: "Chiudi") { layout.toggle(.now) }
            DesktopLinkText(
                text: player.context.id == nil ? (song.album ?? "") : t(player.context.title),
                size: 16, weight: .bold, color: Theme.Color.textPrimary
            ) {
                if let route = player.context.route ?? song.albumId.map({ .album(id: $0, title: song.album ?? "") }) {
                    layout.open(route)
                }
            }
            Spacer(minLength: 0)
            DesktopBarButton(symbol: "ellipsis", help: "Altre opzioni") { menuTarget = song }
            DesktopBarButton(symbol: "arrow.up.left.and.arrow.down.right", size: 13, help: "Allarga") { layout.expanded = true }
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    private func titleRow(_ song: Song, size: CGFloat = 24) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                DesktopLinkText(text: song.title, size: size, weight: .bold, color: Theme.Color.textPrimary) {
                    if let id = song.albumId { layout.open(.album(id: id, title: song.album ?? "")) }
                }
                DesktopLinkText(text: song.artist ?? "", size: 16, color: Theme.Color.textSecondary) {
                    if let id = song.artistId { layout.open(.artist(id: id, name: song.artist ?? "")) }
                }
            }
            Spacer(minLength: 0)
            if player.isCurrentSuggested {
                DesktopBarButton(symbol: "xmark", help: "Togli dai consigli") { player.rejectCurrentSuggestion() }
                DesktopBarButton(symbol: "plus.circle", size: 18, help: "Aggiungi") { player.keepCurrentSuggestion() }
            } else {
                SaveToggleButton(
                    isSaved: library.isLiked(song),
                    size: 20,
                    tint: Theme.Color.textSecondary,
                    onSave: { library.toggleLike(song: song) },
                    onOpenSaved: { savedInTarget = song }
                )
                .frame(width: 32, height: 32)
            }
        }
    }
}

extension PlaybackContext {
    /// La pagina da cui viene la musica, se ne ha una.
    var route: Route? {
        guard let id else { return kind == .liked ? .likedSongs : nil }
        switch kind {
        case .album: return .album(id: id, title: title)
        case .playlist: return .playlist(id: id, name: title)
        case .artist: return .artist(id: id, name: title)
        case .liked: return .likedSongs
        default: return nil
        }
    }
}

/// "Informazioni sull'artista" nel pannello.
struct DesktopArtistCard: View {

    @ObservedObject var details: NowDetails
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var navigator: Navigator

    var body: some View {
        if let artist = details.artist {
            Button { DesktopLayout.shared.open(.artist(id: artist.id, name: artist.name)) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .topLeading) {
                        ArtistBanner(
                            url: details.artistInfo?.largeImageUrl.flatMap(URL.init)
                                ?? ArtistImageCache.shared.image(for: artist.id),
                            tint: details.tint
                        )
                        .frame(height: 200)
                        .clipped()

                        Text("Informazioni sull'artista")
                            .font(Typography.system(16, .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                            .padding(16)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(artist.name)
                                .font(Typography.system(16, .bold))
                                .foregroundStyle(Theme.Color.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            PillButton(title: library.isFollowed(artist) ? "Segui già" : "Segui") {
                                library.toggleFollow(artist: artist)
                            }
                        }
                        Text(tCount(artist.albumCount ?? 0, one: "1 album nella tua libreria", many: "%lld album nella tua libreria"))
                            .font(Typography.system(14))
                            .foregroundStyle(Theme.Color.textSecondary)
                        if let biography = details.artistInfo?.biography?.strippingHTML, !biography.isEmpty {
                            Text(biography)
                                .font(Typography.system(14))
                                .foregroundStyle(Theme.Color.textSecondary)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                                .padding(.top, 6)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
                .background(Theme.Color.surfaceHighlight)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.99))
            .onRightClick(top: true) { navigator.contextTarget = .artist(artist) }
        }
    }
}

/// "Prossimo in coda" in fondo al pannello (webapp `NextCard.svelte`).
struct DesktopNextCard: View {

    @EnvironmentObject private var player: PlayerEngine
    @ObservedObject private var layout = DesktopLayout.shared

    var body: some View {
        if let next = player.q.upcoming.first {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Prossimo in coda")
                        .font(Typography.system(16, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                    Spacer()
                    DesktopLinkText(text: t("Apri la coda"), size: 14, weight: .bold, color: Theme.Color.textSecondary) {
                        layout.closeExpanded()
                        layout.panel = .queue
                    }
                }
                Button { player.next() } label: {
                    HStack(spacing: 12) {
                        Artwork(coverArt: next.song.coverArt, size: 48, cornerRadius: 4)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(next.song.title)
                                .font(Typography.system(16))
                                .foregroundStyle(Theme.Color.textPrimary)
                                .lineLimit(1)
                            Text(next.song.artist ?? "")
                                .font(Typography.system(14))
                                .foregroundStyle(Theme.Color.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.hand)
                .songContextMenu(next.song, top: true)
            }
            .padding(16)
            .background(Theme.Color.surfaceHighlight)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

/// Il testo nel pannello a destra.
struct DesktopLyricsPanel: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @StateObject private var details = NowDetails()

    var body: some View {
        Group {
            if let song = player.currentSong, let lyrics = details.lyrics {
                LyricsView(song: song, lyric: lyrics, tint: details.tint, embeddedFontSize: 22)
            } else {
                // mentre il testo arriva non si dice che non c'è
                Text(player.currentSong != nil && details.lyricsKnown ? t("Nessun testo per questo brano") : "")
                    .font(Typography.system(16, .bold))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: player.currentSong?.id) { await details.load(player.currentSong, client: session.client) }
    }
}

/// Il mini player (webapp `MiniWindow.svelte`, il "Miniplayer" di Spotify desktop):
/// copertina, brano e comandi in una finestrella sempre in primo piano.
/// ponytail: non è una seconda finestra, è questa che si rimpicciolisce; una scena
/// a parte se servirà tenere aperte tutte e due.
enum DesktopMiniWindow {

    private static var savedFrame: CGRect?
    private static let side: CGFloat = 320

    @MainActor
    static func toggle() {
        let layout = DesktopLayout.shared
        #if targetEnvironment(macCatalyst)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let frame = scene.effectiveGeometry.systemFrame
        if layout.mini {
            scene.sizeRestrictions?.minimumSize = CGSize(width: 940, height: 600)
            scene.sizeRestrictions?.maximumSize = CGSize(width: 10000, height: 10000)
            if let savedFrame { scene.requestGeometryUpdate(.Mac(systemFrame: savedFrame)) }
        } else {
            if DesktopWindow.isFullScreen { DesktopWindow.toggleFullScreen() }
            layout.expanded = false
            savedFrame = frame
            scene.sizeRestrictions?.minimumSize = CGSize(width: 200, height: 200)
            scene.sizeRestrictions?.maximumSize = CGSize(width: 480, height: 480)
            // nello stesso angolo in alto a destra della finestra grande
            scene.requestGeometryUpdate(.Mac(systemFrame: CGRect(x: frame.maxX - side, y: frame.minY, width: side, height: side)))
        }
        #endif
        layout.mini.toggle()
        DesktopWindow.setFloating(layout.mini)
    }
}

struct DesktopMiniPlayer: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @State private var isHovered = false

    var body: some View {
        let song = player.currentSong
        return GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                Color(hex: 0x282828)
                Artwork(coverArt: song?.coverArt, size: max(proxy.size.width, proxy.size.height), cornerRadius: 0)
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: UnitPoint(x: 0.5, y: 0.35), endPoint: .bottom)

                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song?.title ?? "")
                            .font(Typography.system(16, .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(song?.artist ?? "")
                            .font(Typography.system(13))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .lineLimit(1)
                    }
                    HStack(spacing: 24) {
                        button("backward.end.fill", help: "Precedente") { player.previous() }
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(Typography.system(18))
                                .foregroundStyle(.black)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(.white))
                        }
                        .buttonStyle(PressableButtonStyle())
                        .help(t(player.isPlaying ? "Metti in pausa" : "Riproduci"))
                        button("forward.end.fill", help: "Successivo") { player.next() }
                    }
                    .frame(maxWidth: .infinity)
                    GeometryReader { bar in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.3))
                            Capsule().fill(.white).frame(width: bar.size.width * min(1, max(0, player.progress)))
                        }
                    }
                    .frame(height: 4)
                }
                .padding(16)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .overlay(alignment: .topTrailing) {
            // torna alla finestra grande
            Button { DesktopMiniWindow.toggle() } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(Typography.system(12, .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.black.opacity(0.6)))
            }
            .buttonStyle(PressableButtonStyle())
            .help(t("Chiudi il mini player"))
            .padding(8)
            .opacity(isHovered ? 1 : 0)
        }
        .onHover { isHovered = $0 }
        .songContextMenu(song)
        .ignoresSafeArea()
    }

    private func button(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(Typography.system(20)).foregroundStyle(.white)
        }
        .buttonStyle(PressableButtonStyle())
        .help(t(help))
    }
}
