import SwiftUI

/// "In riproduzione" allargato a tutta la finestra (webapp `ExpandedNow.svelte`),
/// come Spotify desktop: in alto a destra le viste (copertina, Canvas, artista,
/// testo; quella che manca è spenta), al centro quella scelta, sotto i crediti e
/// il prossimo in coda. Parte dal Canvas se il brano ne ha uno, altrimenti dalla
/// copertina; la vista scelta resta fra un brano e l'altro e torna alla copertina
/// se il brano non ce l'ha. Si chiude con Esc o con le frecce verso l'interno.
struct DesktopExpandedNow: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var layout = DesktopLayout.shared
    @StateObject private var details = NowDetails()

    enum Mode: CaseIterable {
        case cover, canvas, artist, lyrics

        var label: String {
            switch self {
            case .cover: return "Copertina"
            case .canvas: return "Canvas"
            case .artist: return "Artista"
            case .lyrics: return "Testo"
            }
        }

        var symbol: String {
            switch self {
            case .cover: return "opticaldisc"
            case .canvas: return "play.rectangle"
            case .artist: return "person"
            case .lyrics: return "music.mic"
            }
        }
    }

    @State private var chosen: Mode?
    @State private var menuTarget: Song?
    @State private var isFullScreen = DesktopWindow.isFullScreen

    private func isAvailable(_ mode: Mode) -> Bool {
        switch mode {
        case .cover: return true
        case .canvas: return details.canvasURL != nil
        case .artist: return details.artist != nil
        case .lyrics: return !(details.lyrics?.line ?? []).isEmpty
        }
    }

    private var mode: Mode {
        if let chosen, chosen != .canvas, isAvailable(chosen) { return chosen }
        return details.canvasURL != nil ? .canvas : .cover
    }

    var body: some View {
        if let song = player.currentSong {
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    top(song)
                    if mode == .lyrics, let lyrics = details.lyrics {
                        LyricsView(song: song, lyric: lyrics, tint: details.tint, embeddedFontSize: 36)
                    } else {
                        ScrollView {
                            VStack(spacing: 24) {
                                // la vista riempie la finestra sopra le card, che spuntano in fondo
                                stage(song, height: max(240, proxy.size.height - 180), width: proxy.size.width - 96)
                                if mode == .artist, let biography = details.artistInfo?.biography?.strippingHTML, !biography.isEmpty {
                                    Text(biography)
                                        .font(Typography.system(16))
                                        .lineSpacing(6)
                                        .foregroundStyle(Color.white.opacity(0.85))
                                        .frame(maxWidth: 900, alignment: .leading)
                                }
                                cards(song)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 48)
                            .padding(.top, 24)
                            .padding(.bottom, 32)
                        }
                    }
                }
            }
            .background {
                ZStack {
                    Color.black
                    details.tint.opacity(0.75)
                    LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3))
                }
                .ignoresSafeArea()
            }
            // Esc: `onExitCommand` su Catalyst non c'è
            .background {
                Button("") { layout.closeExpanded() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
            }
            .task(id: song.id) { await details.load(song, client: session.client) }
            .task(id: song.id) {
                await details.loadCanvas(song, session: session, connectivity: connectivity, reduceMotion: reduceMotion)
            }
            .onRightClick(top: true) { menuTarget = song }
            .slideUpSheet(item: $menuTarget, heightRatio: 0.62) { SongActionSheet(song: $0) }
            .onAppear { isFullScreen = DesktopWindow.isFullScreen }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("NSWindowDidEnterFullScreenNotification"))) { _ in
                isFullScreen = true
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("NSWindowDidExitFullScreenNotification"))) { _ in
                isFullScreen = false
            }
        }
    }

    private func top(_ song: Song) -> some View {
        HStack(spacing: 8) {
            DesktopLinkText(
                text: player.context.id == nil ? (song.album ?? "") : t(player.context.title),
                size: 16, weight: .bold, color: .white
            ) {
                guard let route = player.context.route else { return }
                layout.closeExpanded()
                layout.open(route)
            }
            Spacer(minLength: 8)
            ForEach(Mode.allCases, id: \.self) { option in
                DesktopBarButton(symbol: option.symbol, isOn: mode == option, help: option.label) { chosen = option }
                    .disabled(!isAvailable(option))
            }
            Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1, height: 24).padding(.horizontal, 8)
            DesktopBarButton(symbol: "ellipsis", help: "Altre opzioni") { menuTarget = song }
            DesktopBarButton(
                symbol: isFullScreen ? "arrow.down.right.and.arrow.up.left.square" : "arrow.up.left.and.arrow.down.right.square",
                help: isFullScreen ? "Esci da schermo intero" : "Schermo intero"
            ) {
                DesktopWindow.toggleFullScreen()
                isFullScreen.toggle()
            }
            DesktopBarButton(symbol: "arrow.down.right.and.arrow.up.left", size: 13, help: "Riduci") { layout.closeExpanded() }
        }
        // a sinistra i tre bottoni della finestra
        .padding(.leading, 88)
        .padding(.trailing, 24)
        .padding(.top, 16)
    }

    @ViewBuilder
    private func stage(_ song: Song, height: CGFloat, width: CGFloat) -> some View {
        switch mode {
        case .canvas:
            if let canvasURL = details.canvasURL {
                CanvasView(url: canvasURL, isPlaying: player.isPlaying)
                    .id(canvasURL)
                    .frame(width: height * 9 / 16, height: height)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 16)
            }
        case .artist:
            let side = min(height, width * 9 / 16)
            Button {
                guard let artist = details.artist else { return }
                layout.closeExpanded()
                layout.open(.artist(id: artist.id, name: artist.name))
            } label: {
                ArtistBanner(
                    url: details.artistInfo?.largeImageUrl.flatMap(URL.init)
                        ?? details.artist.flatMap { ArtistImageCache.shared.image(for: $0.id) },
                    tint: details.tint
                )
                .frame(width: side * 16 / 9, height: side)
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    Text(details.artist?.name ?? song.artist ?? "")
                        .font(Typography.system(min(64, max(32, width * 0.05)), .heavy))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 12, y: 2)
                        .padding(24)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .shadow(color: .black.opacity(0.5), radius: 24, y: 16)
            }
            .buttonStyle(.hand)
        case .cover, .lyrics:
            Artwork(coverArt: song.coverArt, size: min(height, width), cornerRadius: 8)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 16)
        }
    }

    private func cards(_ song: Song) -> some View {
        HStack(alignment: .top, spacing: 24) {
            if session.isRuscello {
                CreditsSheet(song: song)
                    .id(song.id)
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            DesktopNextCard()
        }
        .frame(maxWidth: 1400)
    }
}
