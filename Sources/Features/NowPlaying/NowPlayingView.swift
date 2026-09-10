import SwiftUI

/// Riproduzione a schermo intero: copertina grande, barra di avanzamento,
/// controlli di trasporto e, in fondo, testo e coda.
struct NowPlayingView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var tint: Color = Theme.Color.artworkPlaceholder
    @State private var dragOffset: CGFloat = 0
    @State private var isQueuePresented = false
    @State private var isMenuPresented = false
    @State private var isLyricsPresented = false
    @State private var lyrics: LyricsPayload.Lyric?
    /// Valore mostrato mentre si trascina la barra, prima che il player si sposti davvero.
    @State private var scrubValue: Double = 0

    private var song: Song? { player.currentSong }

    var body: some View {
        ZStack {
            background

            if let song {
                VStack(spacing: 0) {
                    topBar(for: song)
                        .padding(.bottom, 4)

                    Spacer(minLength: 8)

                    Artwork(
                        coverArt: song.coverArt,
                        size: artworkSize,
                        cornerRadius: 8
                    )
                    .shadow(color: .black.opacity(0.55), radius: 26, y: 14)
                    .id(song.id)
                    .transition(.opacity)

                    Spacer(minLength: 16)

                    titleRow(for: song)
                        .padding(.bottom, 18)

                    progressSection
                        .padding(.bottom, 14)

                    transportControls
                        .padding(.bottom, 18)

                    bottomBar

                    bottomCard
                        .padding(.top, 14)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 12)
            } else {
                // Se la coda si svuota mentre la schermata è aperta, si torna indietro.
                Color.clear.onAppear { dismiss() }
            }
        }
        .offset(y: dragOffset)
        .gesture(dismissGesture)
        .animation(Theme.Motion.sheet, value: dragOffset)
        .task(id: song?.id) { await refreshForCurrentSong() }
        #if DEBUG
        .onAppear {
            if DebugAutoLogin.opensQueue {
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    isQueuePresented = true
                }
            }
        }
        #endif
        .sheet(isPresented: $isQueuePresented) { QueueView() }
        .sheet(isPresented: $isMenuPresented) {
            if let song { SongActionSheet(song: song, opensOverNowPlaying: true) }
        }
        .sheet(isPresented: $isLyricsPresented) {
            if let song, let lyrics { LyricsView(song: song, lyric: lyrics, tint: tint) }
        }
    }

    /// La copertina si adatta anche all'altezza: con l'anteprima del testo in fondo
    /// una copertina a tutta larghezza non lascerebbe spazio ai comandi.
    private var artworkSize: CGFloat {
        let screen = UIScreen.main.bounds
        return min(screen.width - 48, screen.height * 0.32)
    }

    /// Sfondo sfumato dal colore della copertina al nero.
    private var background: some View {
        LinearGradient(
            colors: [tint, tint.opacity(0.45), Theme.Color.black],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.5), value: tint)
    }

    /// Trascinare verso il basso chiude la schermata, con resistenza crescente.
    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > 140 || value.predictedEndTranslation.height > 260 {
                    dismiss()
                } else {
                    dragOffset = 0
                }
            }
    }

    // MARK: Barra superiore

    private func topBar(for song: Song) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Chiudi")

            Spacer(minLength: 0)

            VStack(spacing: 2) {
                Text(contextLabel.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .tracking(0.6)
                Text(player.context.title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button { isMenuPresented = true } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Altre opzioni")
        }
    }

    private var contextLabel: String {
        switch player.context.kind {
        case .album: return "In riproduzione dall'album"
        case .playlist: return "In riproduzione dalla playlist"
        case .artist: return "In riproduzione dall'artista"
        case .search: return "In riproduzione dalla ricerca"
        case .radio: return "Radio"
        case .mix: return "In riproduzione dal mix"
        case .liked: return "In riproduzione da"
        case .queue: return "In riproduzione"
        }
    }

    // MARK: Titolo e cuore

    private func titleRow(for song: Song) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)

                if let artist = song.artist {
                    Text(artist)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Button {
                library.toggleLike(song: song)
            } label: {
                Image(systemName: library.isLiked(song) ? "heart.fill" : "heart")
                    .font(.system(size: 22))
                    .foregroundStyle(library.isLiked(song) ? Theme.Color.accent : Theme.Color.textSecondary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(library.isLiked(song) ? "Rimuovi dai preferiti" : "Aggiungi ai preferiti")
        }
    }

    // MARK: Avanzamento

    private var progressSection: some View {
        VStack(spacing: 6) {
            ScrubBar(
                value: player.isScrubbing ? scrubValue : player.progress,
                onEditingChanged: { editing, value in
                    player.isScrubbing = editing
                    scrubValue = value
                    if !editing { player.seek(toFraction: value) }
                }
            )

            HStack {
                Text(Song.formatDuration(Int(displayedElapsed)))
                Spacer()
                Text("-" + Song.formatDuration(Int(max(0, player.duration - displayedElapsed))))
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.Color.textSecondary)
            .monospacedDigit()
        }
    }

    private var displayedElapsed: Double {
        player.isScrubbing ? scrubValue * player.duration : player.elapsed
    }

    // MARK: Controlli

    private var transportControls: some View {
        HStack {
            Button {
                player.shuffleEnabled.toggle()
            } label: {
                ZStack {
                    Image(systemName: "shuffle")
                        .font(.system(size: 20))
                        .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.textSecondary)
                    // Il puntino sotto l'icona segnala la modalità attiva, come nell'originale.
                    if player.shuffleEnabled {
                        Circle()
                            .fill(Theme.Color.accent)
                            .frame(width: 4, height: 4)
                            .offset(y: 15)
                    }
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            Spacer()

            Button { player.previous() } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Brano precedente")

            Spacer()

            Button { player.togglePlayPause() } label: {
                ZStack {
                    Circle().fill(Theme.Color.textPrimary)
                    if player.isBuffering {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.black)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.black)
                            .offset(x: player.isPlaying ? 0 : 2)
                    }
                }
                .frame(width: 64, height: 64)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))
            .accessibilityLabel(player.isPlaying ? "Metti in pausa" : "Riproduci")

            Spacer()

            Button { player.next() } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(player.canSkipForward ? Theme.Color.textPrimary : Theme.Color.textTertiary)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(!player.canSkipForward)
            .accessibilityLabel("Brano successivo")

            Spacer()

            Button { player.cycleRepeatMode() } label: {
                ZStack {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                        .font(.system(size: 20))
                        .foregroundStyle(player.repeatMode == .off ? Theme.Color.textSecondary : Theme.Color.accent)
                    if player.repeatMode != .off {
                        Circle()
                            .fill(Theme.Color.accent)
                            .frame(width: 4, height: 4)
                            .offset(y: 15)
                    }
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(repeatAccessibilityLabel)
        }
    }

    private var repeatAccessibilityLabel: String {
        switch player.repeatMode {
        case .off: return "Attiva la ripetizione"
        case .all: return "Ripeti tutta la coda, tocca per ripetere un solo brano"
        case .one: return "Ripeti un solo brano, tocca per disattivare"
        }
    }

    // MARK: Barra inferiore

    private var bottomBar: some View {
        HStack {
            // La scelta dell'uscita audio è affidata al selettore di sistema.
            AirPlayRouteButton()
                .frame(width: 44, height: 44)
                .accessibilityLabel("Scegli dispositivo di riproduzione")

            Spacer()

            Button { isQueuePresented = true } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Mostra la coda")
        }
    }

    /// In fondo compare l'anteprima del testo quando il brano ne ha uno,
    /// altrimenti il brano successivo, come nell'originale.
    @ViewBuilder
    private var bottomCard: some View {
        if let lyrics, !previewLines.isEmpty {
            LyricsPreviewCard(lyric: lyrics, tint: tint, lines: previewLines) {
                isLyricsPresented = true
            }
        } else {
            upNextTeaser
        }
    }

    /// Righe da mostrare nell'anteprima: quella in corso e le due successive.
    private var previewLines: [String] {
        guard let lyrics, let all = lyrics.line, !all.isEmpty else { return [] }
        let milliseconds = Int(player.elapsed * 1000)
        let current = all.lastIndex { ($0.start ?? 0) <= milliseconds } ?? 0
        return all[current...]
            .prefix(2)
            .map { $0.value.isEmpty ? "♪" : $0.value }
    }

    /// Anteprima del brano successivo, toccabile per aprire la coda.
    @ViewBuilder
    private var upNextTeaser: some View {
        if player.queue.indices.contains(player.currentIndex + 1) {
            let next = player.queue[player.currentIndex + 1]
            Button { isQueuePresented = true } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("In arrivo")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.Color.textSecondary)
                            .tracking(0.4)
                        Text(next.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Artwork(coverArt: next.coverArt, size: 36)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                )
            }
            .buttonStyle(PressableButtonStyle(scale: 0.98))
        }
    }

    // MARK: Aggiornamenti

    private func refreshForCurrentSong() async {
        guard let song, let client = session.client else { return }

        if let cached = DominantColorCache.shared.cached(for: song.coverArt) {
            tint = cached
        } else if let resolved = await DominantColorCache.shared.resolve(
            key: song.coverArt,
            url: client.coverArtURL(song.coverArt, size: 120)
        ) {
            tint = resolved
        }

        lyrics = try? await client.lyrics(songId: song.id)
    }
}

/// Barra di avanzamento trascinabile: sottile a riposo, più spessa mentre si trascina.
struct ScrubBar: View {

    let value: Double
    let onEditingChanged: (Bool, Double) -> Void

    @State private var isDragging = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height: CGFloat = isDragging ? 6 : 4

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Color.track)
                    .frame(height: height)

                Capsule()
                    .fill(Theme.Color.textPrimary)
                    .frame(width: max(0, min(width, width * value)), height: height)

                Circle()
                    .fill(Theme.Color.textPrimary)
                    .frame(width: 12, height: 12)
                    .offset(x: max(0, min(width - 12, width * value - 6)))
                    .opacity(isDragging ? 1 : 0)
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                        }
                        onEditingChanged(true, clamp(drag.location.x / width))
                    }
                    .onEnded { drag in
                        isDragging = false
                        onEditingChanged(false, clamp(drag.location.x / width))
                    }
            )
            .animation(.easeOut(duration: 0.15), value: isDragging)
        }
        .frame(height: 24)
        .accessibilityElement()
        .accessibilityLabel("Avanzamento del brano")
        .accessibilityValue("\(Int(value * 100)) per cento")
    }

    private func clamp(_ raw: Double) -> Double {
        min(max(raw, 0), 1)
    }
}
