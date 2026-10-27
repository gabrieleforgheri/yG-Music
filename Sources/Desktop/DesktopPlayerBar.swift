import SwiftUI

/// La barra dei comandi in basso, come Spotify desktop (webapp `PlayerBar.svelte`):
/// a sinistra il brano (la copertina apre e chiude il pannello "In riproduzione"),
/// al centro i comandi e il tempo, a destra testo, coda, dispositivi, volume, mini
/// player e schermo intero. Sempre lì, anche senza brano.
struct DesktopPlayerBar: View {

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var navigator: Navigator
    @ObservedObject private var layout = DesktopLayout.shared
    @ObservedObject private var connect = ConnectService.shared

    var onDevices: () -> Void
    var onSavedTapped: (Song) -> Void

    /// Valore mostrato mentre si trascina la barra del tempo.
    @State private var scrubValue: Double = 0
    /// Il volume da ridare togliendo il silenzioso.

    private var song: Song? { player.currentSong }

    var body: some View {
        GeometryReader { proxy in
            let side = max(180, proxy.size.width * 0.3)
            HStack(spacing: 0) {
                now.frame(width: side, alignment: .leading)
                center.frame(maxWidth: 720).frame(maxWidth: .infinity)
                right.frame(width: side, alignment: .trailing)
            }
            .padding(.horizontal, 8)
            .frame(height: proxy.size.height)
        }
        .background(Color.black)
    }

    // MARK: Il brano

    @ViewBuilder
    private var now: some View {
        if let song {
            HStack(spacing: 12) {
                Button { layout.toggle(.now) } label: {
                    Artwork(coverArt: song.coverArt, size: 56, cornerRadius: 4)
                }
                .buttonStyle(.hand)
                .padding(.leading, 8)
                .help(t(layout.panel == .now ? "Nascondi la vista In riproduzione" : "Mostra la vista In riproduzione"))

                VStack(alignment: .leading, spacing: 1) {
                    DesktopLinkText(text: song.title, size: 14, color: Theme.Color.textPrimary) {
                        if let id = song.albumId { layout.open(.album(id: id, title: song.album ?? "")) }
                    }
                    DesktopLinkText(text: song.artist ?? "", size: 12, color: Theme.Color.textSecondary) {
                        if let id = song.artistId { layout.open(.artist(id: id, name: song.artist ?? "")) }
                    }
                }

                SaveToggleButton(
                    isSaved: library.isLiked(song),
                    size: 18,
                    tint: Theme.Color.textSecondary,
                    onSave: { library.toggleLike(song: song) },
                    onOpenSaved: { onSavedTapped(song) }
                )
                .frame(width: 32, height: 32)

                Spacer(minLength: 0)
            }
            .songContextMenu(song)
        }
    }

    // MARK: I comandi

    private var center: some View {
        VStack(spacing: 2) {
            HStack(spacing: 16) {
                DesktopBarButton(
                    symbol: "shuffle", isOn: player.shuffleEnabled,
                    badge: player.smartEnabled ? "sparkle" : nil,
                    help: "Riproduzione casuale"
                ) { player.toggleShuffle() }

                DesktopBarButton(symbol: "backward.end.fill", isStrong: true, help: "Precedente") { player.previous() }
                    .disabled(song == nil)

                Button { player.togglePlayPause() } label: {
                    ZStack {
                        Circle().fill(Color.white)
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(Typography.system(14))
                            .foregroundStyle(.black)
                            .offset(x: player.isPlaying ? 0 : 1)
                    }
                    .frame(width: 32, height: 32)
                    .opacity(song == nil ? 0.4 : 1)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.94))
                .disabled(song == nil)
                .help(t(player.isPlaying ? "Metti in pausa" : "Riproduci"))

                DesktopBarButton(symbol: "forward.end.fill", isStrong: true, help: "Successivo") { player.next() }
                    .disabled(song == nil || !player.canSkipForward)

                DesktopBarButton(
                    symbol: player.repeatMode == .one ? "repeat.1" : "repeat",
                    isOn: player.repeatMode != .off,
                    help: player.repeatMode == .one ? "Ripeti brano" : player.repeatMode == .all ? "Ripeti tutto" : "Ripeti"
                ) { player.cycleRepeatMode() }
            }

            HStack(spacing: 8) {
                Text(Self.clock(player.isScrubbing ? scrubValue * player.duration : player.elapsed))
                    .frame(width: 40, alignment: .trailing)
                DesktopSlider(value: song == nil ? 0 : (player.isScrubbing ? scrubValue : player.progress), loading: player.isBuffering) { editing, value in
                    scrubValue = value
                    player.isScrubbing = editing
                    if !editing { player.seek(toFraction: value) }
                }
                .disabled(song == nil)
                Text(Self.clock(song == nil ? 0 : player.duration))
                    .frame(width: 40, alignment: .leading)
            }
            .font(Typography.system(11))
            .monospacedDigit()
            .foregroundStyle(Theme.Color.textSecondary)
        }
    }

    // MARK: A destra

    private var right: some View {
        HStack(spacing: 4) {
            DesktopBarButton(symbol: "music.mic", isOn: layout.panel == .lyrics, help: "Testo") { layout.toggle(.lyrics) }
                .disabled(song == nil)
            DesktopBarButton(symbol: "list.bullet", isOn: layout.panel == .queue, help: "Coda") { layout.toggle(.queue) }
            DesktopBarButton(
                symbol: player.remote.map { DeviceSheet.icon($0.kind) } ?? "hifispeaker.and.homepod",
                isOn: player.remote != nil, showsDot: false, help: "Connetti a un dispositivo", action: onDevices
            )
            DesktopBarButton(
                symbol: player.volume <= 0 ? "speaker.slash.fill" : player.volume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.2.fill",
                help: player.volume > 0 ? "Silenzia" : "Riattiva audio", action: toggleMute
            )
            DesktopSlider(value: Double(player.volume)) { _, value in
                layout.volumeBeforeMute = nil
                player.volume = Float(value)
            }
            .frame(width: 93)
            .padding(.trailing, 4)
            .accessibilityLabel("Volume")

            DesktopBarButton(symbol: "pip", help: "Apri il mini player") { DesktopMiniWindow.toggle() }
                .disabled(song == nil)
            DesktopBarButton(symbol: "arrow.up.left.and.arrow.down.right", help: "Schermo intero") {
                // come nella webapp: la vista allargata, con la finestra a tutto schermo
                if layout.expanded {
                    layout.closeExpanded()
                } else {
                    layout.expanded = true
                    if !DesktopWindow.isFullScreen { DesktopWindow.toggleFullScreen() }
                }
            }
                .disabled(song == nil)
        }
        .padding(.trailing, 8)
    }

    private func toggleMute() { layout.toggleMute(player) }

    static func clock(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }
}

/// Un'icona della barra: grigia, bianca al passaggio, verde col pallino quando è accesa.
struct DesktopBarButton: View {

    let symbol: String
    var isOn = false
    var isStrong = false
    var showsDot = true
    /// Simbolino in alto a destra (la stellina dello Smart Shuffle).
    var badge: String? = nil
    var size: CGFloat = 15
    let help: String
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            ZStack {
                Image(systemName: symbol)
                    .font(Typography.system(size, .medium))
                if isOn, showsDot {
                    Circle().frame(width: 4, height: 4).offset(y: 14)
                }
                if let badge {
                    Image(systemName: badge).font(Typography.system(8, .bold)).offset(x: 11, y: -8)
                }
            }
            .foregroundStyle(isOn ? Theme.Color.accent : isStrong || isHovered ? Theme.Color.textPrimary : Theme.Color.textSecondary)
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { isHovered = $0 }
        .help(t(help))
        .accessibilityLabel(t(help))
    }
}

/// Testo che si sottolinea al passaggio e apre una pagina (titolo e artista nella barra).
struct DesktopLinkText: View {

    let text: String
    var size: CGFloat
    var weight: Font.Weight = .regular
    var color: Color
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(Typography.system(size, weight))
                .foregroundStyle(isHovered ? Theme.Color.textPrimary : color)
                .underline(isHovered)
                .lineLimit(1)
        }
        .buttonStyle(.hand)
        .onHover { isHovered = $0 }
    }
}

/// La barra del tempo e quella del volume: sottile e bianca, al passaggio verde
/// col pallino. Un clic porta lì, il trascinamento segue il puntatore.
struct DesktopSlider: View {

    let value: Double
    /// Il brano sta caricando: l'impulso dal centro (`LoadingPulse`).
    var loading = false
    /// (sta trascinando, valore fra 0 e 1)
    let onChange: (Bool, Double) -> Void

    @State private var isHovered = false
    @State private var isDragging = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let shown = value.isFinite ? min(max(value, 0), 1) : 0
            let active = isEnabled && (isHovered || isDragging)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.3)).frame(height: 4)
                    .overlay { if loading { LoadingPulse(color: .white) } }
                Capsule().fill(active ? Theme.Color.accent : Color.white).frame(width: max(0, width * shown), height: 4)
                Circle()
                    .fill(Color.white)
                    .frame(width: 12, height: 12)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .offset(x: min(max(0, width * shown - 6), max(0, width - 12)))
                    .opacity(active ? 1 : 0)
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard width > 0 else { return }
                        isDragging = true
                        let ratio = Double(drag.location.x / width)
                        onChange(true, ratio.isFinite ? min(max(ratio, 0), 1) : 0)
                    }
                    .onEnded { drag in
                        guard width > 0 else { return }
                        isDragging = false
                        let ratio = Double(drag.location.x / width)
                        onChange(false, ratio.isFinite ? min(max(ratio, 0), 1) : 0)
                    }
            )
            .onHover { isHovered = $0 }
            .desktopCursor(.hand)
        }
        .frame(height: 24)
    }
}
