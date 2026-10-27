import SwiftUI

/// Riproduzione a schermo intero.
///
/// È una pagina che scorre: la prima schermata è il lettore, sotto compaiono la
/// scheda del testo — che sbuca già dal bordo inferiore, come nell'originale —
/// e la scheda dell'artista.
struct NowPlayingView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var navigator: Navigator

    /// Chiude il lettore: è il contenitore a decidere come.
    var onDismiss: () -> Void
    /// Spostamento verticale condiviso con il contenitore, che lo anima.
    @Binding var dragProgress: CGFloat
    /// Altezza dello schermo, per sapere dove finisce il trascinamento.
    var fullHeight: CGFloat
    /// Fasce di sistema in alto e in basso: lo sfondo le copre, il contenuto no.
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0

    @State private var tint: Color = Theme.Color.artworkPlaceholder
    @State private var scrollOffset: CGFloat = 0
    /// Una sola tendina alla volta e un solo schermo intero alla volta:
    /// con sette presentazioni distinte sulla stessa vista, SwiftUI ogni
    /// tanto ne apriva una diversa da quella richiesta (il tocco sulla coda
    /// mostrava la copertina a tutto schermo).
    @State private var sheet: PlayerSheet?
    @ObservedObject private var connect = ConnectService.shared
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Il Canvas del brano in corso, se ne ha uno e le impostazioni lo consentono.
    @State private var canvasURL: URL?
    /// Vero da quando il video si vede: fino ad allora resta la copertina.
    @State private var canvasOn = false
    @State private var cover: PlayerCover?
    /// Spostamento della copertina dopo il rilascio (uscita e rientro).
    @State private var artworkDrag: CGFloat = 0
    /// Dito sulla copertina: si azzera da solo, anche se il tocco è annullato.
    @GestureState(initialValue: AxisDrag(), resetTransaction: Transaction(animation: Theme.Motion.sheet))
    private var artworkPan: AxisDrag
    /// Dito sulla pagina per chiudere il lettore.
    @GestureState private var dismissDrag = AxisDrag()
    /// Vero dal rilascio che chiude: il gesto che si azzera non deve
    /// richiamare su il lettore mentre sta scendendo.
    @State private var isDismissing = false
    @State private var lyrics: LyricsPayload.Lyric?
    @State private var artist: Artist?
    @State private var artistInfo: ArtistInfo?
    /// Valore mostrato mentre si trascina la barra, prima che il player si sposti.
    @State private var scrubValue: Double = 0

    private var song: Song? { player.currentSong }

    /// Riferimento in fondo alla pagina, usato per lo scorrimento programmato.
    private static let bottomAnchor = "nowPlayingBottom"

    /// Vero quando la pagina è stata scorsa oltre il lettore: la barra in alto
    /// diventa compatta con titolo, artista e comandi.
    private var isScrolledPastPlayer: Bool { scrollOffset > 120 }

    /// Dito che trascina più animazione di uscita/rientro dopo il rilascio.
    private var artworkOffset: CGFloat { artworkPan.horizontal + artworkDrag }

    /// Distanza fra una copertina e la vicina nella giostra.
    private var artworkStride: CGFloat { artworkSize + 28 }

    /// Brano a `step` posizioni dal corrente, se c'è.
    private func neighbour(_ step: Int) -> Song? {
        let index = player.currentIndex + step
        guard player.queue.indices.contains(index) else { return nil }
        return player.queue[index]
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                background
                canvasLayer

                if let song {
                    ScrollViewReader { scroller in
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 12) {
                                playerPage(for: song, height: proxy.size.height - topInset - bottomInset)
                                    .padding(.top, topInset)
                                if let lyrics {
                                    LyricsCard(lyric: lyrics, tint: tint, elapsed: player.elapsed) {
                                        cover = .lyrics
                                    }
                                    .padding(.horizontal, 12)
                                    // Senza questo il tocco vicino al bordo
                                    // scivolava sulla scheda dell'artista sotto.
                                    .zIndex(1)
                                }
                                aboutArtist
                                Color.clear.frame(height: 24).id(Self.bottomAnchor)
                            }
                            .background(ScrollOffsetReader(offset: $scrollOffset))
                        }
                        #if DEBUG
                        .onAppear {
                            guard DebugAutoLogin.scrollsToBottom else { return }
                            Task {
                                try? await Task.sleep(for: .seconds(3))
                                withAnimation { scroller.scrollTo(Self.bottomAnchor, anchor: .bottom) }
                            }
                        }
                        #endif
                    }
                    .coordinateSpace(name: ScrollOffsetReader.space)
                    // Il trascinamento verso il basso chiude solo dalla cima della
                    // pagina; il gesto però resta sempre agganciato e decide da sé,
                    // perché un gesto che compare a metà tocco (quando la pagina
                    // tornava in cima) restava a mezz'aria senza mai finire.
                    .simultaneousGesture(dismissGesture)

                    compactBar(for: song)
                        .padding(.top, topInset)
                        .opacity(isScrolledPastPlayer ? 1 : 0)
                        .allowsHitTesting(isScrolledPastPlayer)
                        // Sopra lo scorrimento, così i suoi pulsanti vincono.
                        .zIndex(2)
                } else {
                    // Se la coda si svuota mentre la schermata è aperta, si torna indietro.
                    Color.clear.onAppear { onDismiss() }
                }
            }
        }
        .animation(Theme.Motion.control, value: isScrolledPastPlayer)
        // Il contenitore sposta il lettore di quanto dice il dito; quando il
        // gesto si azzera (rilascio o annullamento) il lettore rientra con
        // l'animazione.
        .onChange(of: dismissDrag) { _, drag in
            let height = max(0, drag.vertical)
            if height == 0 {
                guard !isDismissing else { return }
                withAnimation(Theme.Motion.sheet) { dragProgress = 0 }
            } else {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { dragProgress = height }
            }
        }
        .task(id: song?.id) { await refreshForCurrentSong() }
        .task(id: song?.id) { await refreshCanvas() }
        // Le copertine del brano prima e dopo si scaricano in anticipo: al
        // cambio brano con lo scorrimento la nuova entra subito, invece di
        // lasciare un vuoto finché arriva dalla rete.
        .task(id: player.currentIndex) {
            let neighbours = [player.currentIndex - 1, player.currentIndex + 1]
                .filter { player.queue.indices.contains($0) }
                .map { player.queue[$0].coverArt }
            ArtworkStore.shared.preload(neighbours, client: session.client)
        }
        .slideUpSheet(item: $sheet) { presented in
            switch presented {
            case .queue:
                QueueView()
            case .menu:
                if let song { SongActionSheet(song: song, opensOverNowPlaying: true) }
            case .timer:
                SleepTimerSheet()
            case .devices:
                DeviceSheet()
            case .savedIn(let song):
                SavedInSheet(song: song)
            case .streamInfo:
                if let song { StreamInfoSheet(song: song) }
            }
        }
        .fullScreenCover(item: $cover) { presented in
            switch presented {
            case .lyrics:
                // al cambio brano la pagina resta aperta, vuota finché arriva il testo nuovo
                if let song { LyricsView(song: song, lyric: lyrics ?? LyricsPayload.Lyric(lang: nil, synced: false, line: []), tint: tint) }
            case .artwork:
                if let song { ArtworkViewer(coverArt: song.coverArt, tint: tint) }
            }
        }
        // La comparsa è animata dalla pagina stessa, non dalla presentazione.
        .transaction(value: cover) { $0.disablesAnimations = true }
        #if DEBUG
        .onAppear {
            if DebugAutoLogin.opensLyrics {
                Task {
                    try? await Task.sleep(for: .seconds(3))
                    cover = .lyrics
                }
            }
            if DebugAutoLogin.opensQueue {
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    sheet = .queue
                }
            }
        }
        #endif
    }

    // MARK: Sfondo

    /// Fondo scelto dal tema: sfumatura della tinta, copertina sfocata o
    /// il colore della pagina.
    @ViewBuilder
    private var background: some View {
        switch Theme.layout.playerBackground {
        case .gradient:
            gradientBackground
        case .solid:
            Theme.Color.base.ignoresSafeArea()
        case .blur:
            ZStack {
                // Sotto la copertina, finché arriva, e ai bordi della sfocatura.
                Self.deepened(tint, by: 0.45)
                // In un overlay la copertina, più grande dello schermo, non
                // allarga il contenitore e non sposta il lettore.
                Color.clear.overlay {
                    if let song {
                        Artwork(coverArt: song.coverArt, size: fullHeight * 1.2, cornerRadius: 0)
                            .blur(radius: 70)
                            .opacity(0.9)
                    }
                }
                .clipped()
                // Velo scuro: il testo bianco deve restare leggibile anche su copertine chiare.
                Color.black.opacity(0.38)
            }
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.5), value: song?.coverArt)
        }
    }

    /// ponytail: il video sta fermo dietro la pagina e non scorre col lettore come nella
    /// webapp; da spostare dentro `playerPage` se, scorrendo ai testi, dà fastidio.
    @ViewBuilder
    private var canvasLayer: some View {
        if let canvasURL {
            ZStack {
                CanvasView(url: canvasURL, isPlaying: player.isPlaying) {
                    withAnimation(.easeInOut(duration: 0.6)) { canvasOn = true }
                }
                // come la webapp: scuro in alto e in fondo, dove stanno testi e comandi
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.35), location: 0),
                        .init(color: .clear, location: 0.18),
                        .init(color: .clear, location: 0.4),
                        .init(color: .black.opacity(0.7), location: 0.8),
                        .init(color: Color(red: 0.07, green: 0.07, blue: 0.07), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .ignoresSafeArea()
            .opacity(canvasOn ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .id(canvasURL)
        }
    }

    /// Sfumatura dalla tinta della copertina al nero. I punti di arresto tengono
    /// il colore vivo per gran parte dello schermo invece di spegnersi già a metà.
    private var gradientBackground: some View {
        LinearGradient(
            stops: [
                .init(color: tint, location: 0),
                .init(color: tint, location: 0.45),
                .init(color: Self.deepened(tint, by: 0.55), location: 0.78),
                // In fondo resta una versione scura della tinta, non il nero:
                // il nero pieno schiacciava tutta la parte bassa del lettore.
                .init(color: Self.deepened(tint, by: 0.28), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.5), value: tint)
    }

    /// Versione più cupa della tinta, mantenendone il colore.
    private static func deepened(_ color: Color, by factor: CGFloat) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(UIColor(hue: hue, saturation: saturation, brightness: brightness * factor, alpha: 1))
    }

    /// Trascinamento verso il basso per chiudere.
    ///
    /// La direzione è decisa una volta sola con la stessa regola del gesto
    /// sulla copertina: un colpo di lato, anche storto come lo dà un dito,
    /// cambia brano e non chiude mai; solo un movimento davvero verticale
    /// trascina giù il lettore. Il rilascio chiude con poca strada o un
    /// colpetto deciso.
    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($dismissDrag) { value, state, transaction in
                transaction.disablesAnimations = true
                // Con la pagina scorsa il tocco appartiene allo scorrimento.
                if state.axis == .undecided, scrollOffset > 4 { state.isSuppressed = true }
                state.update(with: value)
            }
            .onEnded { value in
                // Solo se il lettore si è davvero mosso: esclude i tocchi
                // partiti con la pagina scorsa e quelli andati di lato.
                guard dragProgress > 0, AxisDrag.axis(of: value) == .vertical else { return }
                let travelled = value.translation.height
                let projected = value.predictedEndTranslation.height
                if travelled > 55 || projected > 110 {
                    isDismissing = true
                    onDismiss()
                }
            }
    }

    /// Scorrendo la copertina di lato si passa al brano prima o dopo; in
    /// verticale il tocco passa alla chiusura o allo scorrimento della pagina.
    private var artworkSkipGesture: some Gesture {
        // Distanza minima oltre quella dello scorrimento della pagina: un
        // movimento verticale sulla copertina scorre (o chiude), e il cambio
        // brano parte solo quando lo scorrimento ha rinunciato perché il dito
        // va di lato. Con una distanza più bassa la copertina bloccava lo
        // scorrimento della pagina.
        DragGesture(minimumDistance: RowSwipe.minimumDistance, coordinateSpace: .global)
            .updating($artworkPan) { value, state, transaction in
                transaction.disablesAnimations = true
                state.update(with: value)
            }
            .onEnded { value in
                guard AxisDrag.axis(of: value) == .horizontal else { return }

                let travelled = value.translation.width
                let projected = value.predictedEndTranslation.width
                guard abs(travelled) > 40 || abs(projected) > 90 else { return }

                let forward = travelled < 0
                // Senza un brano da quella parte la giostra torna al centro.
                guard neighbour(forward ? 1 : -1) != nil else { return }
                Haptics.change()

                // Il gesto si azzera da solo: si riparte dal punto in cui era e
                // si porta la giostra di una posizione intera.
                let destination: CGFloat = forward ? -artworkStride : artworkStride
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { artworkDrag = travelled }
                withAnimation(.easeOut(duration: 0.24)) { artworkDrag = destination }
                Task {
                    try? await Task.sleep(for: .milliseconds(240))
                    // Nuovo brano al centro e giostra riazzerata nello stesso
                    // fotogramma: le copertine non si spostano.
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        if forward { player.next() } else { player.previous() }
                        artworkDrag = 0
                    }
                }
            }
    }

    /// Pagina da cui è partita la riproduzione, se ne esiste una.
    private var contextRoute: Route? {
        let context = player.context
        switch context.kind {
        case .album:
            guard let id = context.id else { return nil }
            return .album(id: id, title: context.title)
        case .playlist:
            guard let id = context.id else { return nil }
            return .playlist(id: id, name: context.title)
        case .artist:
            guard let id = context.id else { return nil }
            return .artist(id: id, name: context.title)
        case .liked:
            return .likedSongs
        case .search, .radio, .mix, .queue:
            return nil
        }
    }

    private func openContextSource() {
        guard let route = contextRoute else { return }
        onDismiss()
        navigator.open(route)
    }

    // MARK: Prima schermata

    /// Il lettore occupa quasi tutta l'altezza: quel poco che manca lascia
    /// affiorare la scheda del testo dal bordo inferiore.
    private func playerPage(for song: Song, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            topBar

            // Giostra di copertine: quella del brano prima e quella del brano
            // dopo stanno ai lati, fuori vista, e scorrono insieme a quella
            // centrale seguendo il dito. Al rilascio la giostra finisce la
            // corsa e solo allora cambia brano: la copertina che era di lato è
            // già al centro, e la sostituzione non si vede. Prima la copertina
            // usciva e la nuova entrava dopo, con un vuoto in mezzo.
            ZStack {
                if let previous = neighbour(-1) {
                    Artwork(coverArt: previous.coverArt, size: artworkSize, cornerRadius: 6)
                        .offset(x: artworkOffset - artworkStride)
                }
                if let next = neighbour(1) {
                    Artwork(coverArt: next.coverArt, size: artworkSize, cornerRadius: 6)
                        .offset(x: artworkOffset + artworkStride)
                }
                Artwork(coverArt: song.coverArt, size: artworkSize, cornerRadius: 6)
                    .offset(x: artworkOffset)
            }
            // col Canvas la copertina grande lascia il posto al video (il tocco e lo
            // scorrimento fra i brani restano)
            .opacity(canvasOn ? 0 : 1)
            .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
            .frame(width: artworkSize, height: artworkSize)
            .padding(.top, height * 0.062)
            .contentShape(Rectangle())
            .onTapGesture { cover = .artwork }
            .simultaneousGesture(artworkSkipGesture)

            // Lo spazio libero sta tutto qui: titolo e comandi restano ancorati
            // in fondo alla schermata, come nel lettore originale.
            Spacer(minLength: 16)

            titleRow(for: song)
                .padding(.bottom, 10)

            progressSection
                .padding(.bottom, 8)

            transportControls
                .padding(.bottom, 6)

            bottomBar
        }
        .padding(.horizontal, 24)
        .frame(height: max(0, height - 36))
    }

    private var artworkSize: CGFloat {
        let screen = UIScreen.main.bounds
        return min(screen.width - 48, screen.height * 0.40)
    }

    /// In cima solo il nome della sorgente, su una riga sola.
    private var topBar: some View {
        HStack {
            Button { onDismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(Typography.system(17, .semibold))
                    .foregroundStyle(Theme.Color.playerInk)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Chiudi")

            Spacer(minLength: 0)

            Button {
                openContextSource()
            } label: {
                Text(player.context.title)
                    .font(Typography.system(14, .bold))
                    .foregroundStyle(Theme.Color.playerInk)
                    .lineLimit(1)
            }
            .buttonStyle(.hand)
            .disabled(contextRoute == nil)
            .accessibilityIdentifier("player.source")
            .accessibilityHint(contextRoute == nil ? "" : t("Apre la pagina da cui stai ascoltando"))

            Spacer(minLength: 0)

            Button { sheet = .menu } label: {
                Image(systemName: "ellipsis")
                    .font(Typography.system(17))
                    .foregroundStyle(Theme.Color.playerInk)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Altre opzioni")
        }
    }

    /// Titolo, artista e il tondo con il più per salvare fra i preferiti.
    private func titleRow(for song: Song) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Button {
                    guard let albumId = song.albumId, !albumId.isEmpty else { return }
                    onDismiss()
                    navigator.open(.album(id: albumId, title: song.album ?? song.title))
                } label: {
                    Text(song.title)
                        .font(Typography.system(22, .bold))
                        .foregroundStyle(Theme.Color.playerInk)
                        .lineLimit(1)
                }
                .buttonStyle(.hand)

                if let artistName = song.artist {
                    Button {
                        guard let artistId = song.artistId, !artistId.isEmpty else { return }
                        onDismiss()
                        navigator.open(.artist(id: artistId, name: artistName))
                    } label: {
                        Text(artistName)
                            .font(Typography.system(15))
                            .foregroundStyle(Theme.Color.playerInk.opacity(0.72))
                            .lineLimit(1)
                    }
                    .buttonStyle(.hand)
                }
            }

            Spacer(minLength: 0)

            if player.isCurrentSuggested {
                // un consiglio dello Smart Shuffle: "✕" non consigliarlo più, "+" tienilo
                suggestionButton("xmark.circle", label: "Non consigliare più") { player.rejectCurrentSuggestion() }
                suggestionButton("plus.circle", label: "Aggiungi alla playlist") { player.keepCurrentSuggestion() }
            } else {
                SaveToggleButton(
                    isSaved: library.isLiked(song),
                    size: 26,
                    tint: Theme.Color.playerInk.opacity(0.7),
                    onSave: { library.toggleLike(song: song) },
                    onOpenSaved: { sheet = .savedIn(song) }
                )
            }
        }
    }

    private func suggestionButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.change()
            action()
        } label: {
            Image(systemName: symbol)
                .font(Typography.system(26))
                .foregroundStyle(Theme.Color.playerInk.opacity(0.7))
                .frame(width: 40, height: 44)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(t(label))
    }

    // MARK: Avanzamento

    private var progressSection: some View {
        VStack(spacing: 6) {
            ScrubBar(
                value: player.isScrubbing ? scrubValue : player.progress,
                loading: player.isBuffering,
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
            .font(Typography.system(11))
            .foregroundStyle(Theme.Color.playerInk.opacity(0.72))
            .monospacedDigit()
        }
    }

    private var displayedElapsed: Double {
        player.isScrubbing ? scrubValue * player.duration : player.elapsed
    }

    // MARK: Controlli

    /// Casuale, precedente, riproduci, successivo e timer di spegnimento,
    /// nello stesso ordine dell'originale. La ripetizione sta nella coda.
    private var transportControls: some View {
        HStack {
            Button {
                Haptics.change()
                player.toggleShuffle()
            } label: {
                ZStack {
                    Image(systemName: "shuffle")
                        .font(Typography.system(20))
                        .foregroundStyle(player.shuffleEnabled ? Theme.Color.accent : Theme.Color.playerInk)
                    if player.shuffleEnabled {
                        Circle()
                            .fill(Theme.Color.accent)
                            .frame(width: 4, height: 4)
                            .offset(y: 14)
                    }
                    // terzo stato, come Spotify: Smart Shuffle
                    if player.smartEnabled {
                        Image(systemName: "sparkle")
                            .font(Typography.system(9, .bold))
                            .foregroundStyle(Theme.Color.accent)
                            .offset(x: 13, y: -9)
                    }
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.smartEnabled ? "Smart Shuffle attivo" : player.shuffleEnabled ? "Disattiva riproduzione casuale" : "Attiva riproduzione casuale")

            Spacer()

            Button { player.previous() } label: {
                Image(systemName: "backward.end.fill")
                    .font(Typography.system(26))
                    .foregroundStyle(Theme.Color.playerInk)
                    .frame(width: 50, height: 50)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Brano precedente")

            Spacer()

            Button { player.togglePlayPause() } label: {
                ZStack {
                    Circle().fill(Theme.Color.playerInk)
                    // Il simbolo cambia appena si tocca, senza rotellina:
                    // l'attesa di rete non deve farsi sentire.
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(Typography.system(26))
                        .foregroundStyle(Theme.Color.playerOnInk)
                        .offset(x: player.isPlaying ? 0 : 2)
                }
                .frame(width: 62, height: 62)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))
            .accessibilityLabel(player.isPlaying ? "Metti in pausa" : "Riproduci")

            Spacer()

            Button { player.next() } label: {
                Image(systemName: "forward.end.fill")
                    .font(Typography.system(26))
                    .foregroundStyle(player.canSkipForward ? Theme.Color.playerInk : Theme.Color.playerInk.opacity(0.4))
                    .frame(width: 50, height: 50)
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(!player.canSkipForward)
            .accessibilityLabel("Brano successivo")

            Spacer()

            Button { sheet = .timer } label: {
                ZStack {
                    Image(systemName: "timer")
                        .font(Typography.system(20))
                        .foregroundStyle(player.sleepTimer == nil ? Theme.Color.playerInk : Theme.Color.accent)
                    if player.sleepTimer != nil {
                        Circle()
                            .fill(Theme.Color.accent)
                            .frame(width: 4, height: 4)
                            .offset(y: 14)
                    }
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Timer di spegnimento")
        }
    }

    private var bottomBar: some View {
        HStack {
            // con Connect il tasto apre l'elenco dei dispositivi, che ha anche AirPlay
            if connect.enabled {
                Button { sheet = .devices } label: {
                    HStack(spacing: 5) {
                        Image(systemName: player.remote.map { DeviceSheet.icon($0.kind) } ?? "hifispeaker.and.homepod")
                            .font(Typography.system(17))
                        if let remote = player.remote {
                            Text(remote.name)
                                .font(Typography.system(12, .semibold))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(player.remote == nil ? Theme.Color.playerInk : Theme.Color.accent)
                    .frame(minWidth: 44)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel(player.remote.map { t("In riproduzione su %@", $0.name) } ?? t("Connetti a un dispositivo"))
                .accessibilityIdentifier("player.route")
            } else {
                AirPlayRouteButton(tint: UIColor(Theme.Color.playerInk), identifier: "player.route", showsDeviceName: true)
            }

            Spacer()

            Button { sheet = .queue } label: {
                Image(systemName: "list.bullet")
                    .font(Typography.system(17))
                    .foregroundStyle(Theme.Color.playerInk)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Mostra la coda")
            // Identificatore stabile: le prove non devono dipendere dalla lingua.
            .accessibilityIdentifier("player.queue")
        }
    }

    // MARK: Barra compatta

    /// Compare scorrendo oltre il lettore: titolo, artista, salva e riproduci.
    private func compactBar(for song: Song) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(song.title)
                    .font(Typography.system(17, .bold))
                    .foregroundStyle(Theme.Color.playerInk)
                    .lineLimit(1)
                Text(song.artist ?? "")
                    .font(Typography.system(14))
                    .foregroundStyle(Theme.Color.playerInk.opacity(0.7))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            SaveToggleButton(
                isSaved: library.isLiked(song),
                size: 24,
                tint: Theme.Color.playerInk.opacity(0.7),
                onSave: { library.toggleLike(song: song) },
                onOpenSaved: { sheet = .savedIn(song) }
            )

            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(Typography.system(24))
                    .foregroundStyle(Theme.Color.playerInk)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.isPlaying ? "Metti in pausa" : "Riproduci")
            .accessibilityIdentifier("compact.play")
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
        .background(tint.padding(.top, -topInset))
    }

    // MARK: Scheda dell'artista

    @ViewBuilder
    private var aboutArtist: some View {
        if let artist {
            Button {
                onDismiss()
                navigator.open(.artist(id: artist.id, name: artist.name))
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .topLeading) {
                        ArtistBanner(
                            url: artistInfo?.largeImageUrl.flatMap(URL.init)
                                ?? ArtistImageCache.shared.image(for: artist.id),
                            tint: tint
                        )
                            .frame(height: 200)
                            .clipped()

                        Text("Informazioni sull'artista")
                            .font(Typography.system(17, .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
                            .padding(14)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center) {
                            Text(artist.name)
                                .font(Typography.system(19, .bold))
                                .foregroundStyle(Theme.Color.textPrimary)
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            PillButton(title: library.isFollowed(artist) ? "Segui già" : "Segui") {
                                library.toggleFollow(artist: artist)
                            }
                        }

                        Text(albumCountText(artist))
                            .font(Typography.subtitle)
                            .foregroundStyle(Theme.Color.textSecondary)

                        if let biography = artistInfo?.biography?.strippingHTML, !biography.isEmpty {
                            Text(biography)
                                .font(Typography.subtitle)
                                .foregroundStyle(Theme.Color.textSecondary)
                                .lineSpacing(3)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                }
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.Color.surface)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.98))
            .padding(.horizontal, 12)
        }
    }

    private func albumCountText(_ artist: Artist) -> String {
        let count = artist.albumCount ?? 0
        return tCount(count, one: "1 album nella tua libreria", many: "%lld album nella tua libreria")
    }

    // MARK: Aggiornamenti

    private struct CanvasPayload: Decodable { let url: URL? }

    /// Qualche MB a brano: si chiede solo se le impostazioni lo consentono su questa rete,
    /// e mai con Riduci movimento.
    private func refreshCanvas() async {
        canvasURL = nil
        canvasOn = false
        let allowed = connectivity.isExpensive ? session.canvasCellular : session.canvasWifi
        guard let song, allowed, !reduceMotion, !connectivity.isOffline, let ruscello = session.ruscello else { return }
        let url = (try? await ruscello.get("brano/\(song.id)/canvas", as: CanvasPayload.self))?.url
        if !Task.isCancelled { canvasURL = url }
    }

    private func refreshForCurrentSong() async {
        // il testo del brano di prima non resta sotto quello nuovo mentre arriva il suo
        lyrics = nil
        guard let song else { return }

        if let cached = DominantColorCache.shared.cached(for: song.coverArt) {
            tint = cached
        } else if let client = session.client,
                  let resolved = await DominantColorCache.shared.resolve(
                      key: song.coverArt,
                      url: client.coverArtURL(song.coverArt, size: 160)
                  ) {
            tint = resolved
        }

        guard let client = session.client else { return }
        let found = try? await client.lyrics(songId: song.id, artist: song.artist, title: song.title)
        // intanto si è passati a un altro brano: questa risposta è del vecchio
        guard !Task.isCancelled else { return }
        lyrics = found

        if let artistId = song.artistId, !artistId.isEmpty {
            artist = try? await client.artist(id: artistId)
            artistInfo = try? await client.artistInfo(id: artistId)
            await ArtistImageCache.shared.load(artistId: artistId, client: client)
        } else {
            artist = nil
            artistInfo = nil
        }
    }
}

/// Immagine di sfondo della scheda artista.
struct ArtistBanner: View {

    let url: URL?
    let tint: Color

    var body: some View {
        ZStack {
            LinearGradient(colors: [tint, Theme.Color.surface], startPoint: .top, endPoint: .bottom)

            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                    }
                }
            }
        }
    }
}

/// Il brano sta caricando (rete lenta, passaggio Wi-Fi/dati): sulla barra del tempo una luce
/// parte dal centro e si allarga verso i due lati, poi svanisce e riparte.
struct LoadingPulse: View {

    let color: Color

    @State private var spread = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(color)
                .frame(width: reduceMotion ? proxy.size.width : (spread ? proxy.size.width : 0))
                .opacity(reduceMotion ? (spread ? 0.15 : 0.6) : (spread ? 0 : 0.9))
                .frame(maxWidth: .infinity)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: reduceMotion)) { spread = true }
        }
    }
}

/// Barra di avanzamento trascinabile: sottile a riposo, più spessa mentre si trascina.
struct ScrubBar: View {

    let value: Double
    /// Il brano sta caricando: l'impulso dal centro (`LoadingPulse`).
    var loading = false
    let onEditingChanged: (Bool, Double) -> Void

    @State private var isDragging = false
    /// Ultima posizione comunicata durante il trascinamento.
    @State private var position: Double = 0

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height: CGFloat = isDragging ? 6 : 4

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Color.playerInk.opacity(0.32))
                    .frame(height: height)
                    .overlay { if loading { LoadingPulse(color: Theme.Color.playerInk) } }

                Capsule()
                    .fill(Theme.Color.playerInk)
                    .frame(width: max(0, min(width, width * value)), height: height)

                Circle()
                    .fill(Theme.Color.playerInk)
                    .frame(width: 12, height: 12)
                    .offset(x: max(0, min(width - 12, width * value - 6)))
                    .opacity(isDragging ? 1 : 0)
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            // Un tocco secco porta la posizione lì.
            .onTapGesture { location in
                onEditingChanged(true, clamp(location.x / width))
                onEditingChanged(false, clamp(location.x / width))
            }
            // Stessa regola delle righe: distanza minima oltre quella dello
            // scorrimento della pagina e direzione decisa una volta sola. Uno
            // scorrimento verticale che parte dalla barra fa scorrere la
            // pagina; il trascinamento di lato sposta la posizione. Le altre
            // strade (trascinamento immediato, pressione e poi trascinamento)
            // bloccavano lo scorrimento sotto un dito vero.
            .simultaneousGesture(
                DragGesture(minimumDistance: RowSwipe.minimumDistance, coordinateSpace: .local)
                    .onChanged { drag in
                        if !isDragging {
                            guard AxisDrag.axis(of: drag) == .horizontal else { return }
                            isDragging = true
                        }
                        position = clamp(drag.location.x / width)
                        onEditingChanged(true, position)
                    }
                    .onEnded { _ in
                        guard isDragging else { return }
                        isDragging = false
                        onEditingChanged(false, position)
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

/// Scelta della durata del timer di spegnimento, come scheda dal basso.
struct SleepTimerSheet: View {

    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.sheetDismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Text("Timer di spegnimento")
                    .font(Typography.system(13, .bold))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.top, 18)
                    .padding(.bottom, 8)

                ForEach(SleepTimerOption.all) { option in
                    Button {
                        player.setSleepTimer(option)
                        dismiss()
                    } label: {
                        HStack {
                            Text(t(option.title))
                                .font(Typography.system(17))
                                .foregroundStyle(player.sleepTimer == option ? Theme.Color.accent : Theme.Color.textPrimary)
                            Spacer(minLength: 8)
                            if player.sleepTimer == option {
                                Image(systemName: "checkmark")
                                    .font(Typography.system(15, .semibold))
                                    .foregroundStyle(Theme.Color.accent)
                            }
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .frame(height: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.hand)
                }

                if player.sleepTimer != nil {
                    Button {
                        player.setSleepTimer(nil)
                        dismiss()
                    } label: {
                        Text("Disattiva il timer")
                            .font(Typography.system(17))
                            .foregroundStyle(Theme.Color.error)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .frame(height: 48)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.hand)
                }

                Spacer(minLength: 0)
            }
        }
    }
}

/// Tendine del lettore, una alla volta.
enum PlayerSheet: Identifiable, Hashable, SheetSized {
    case queue, menu, timer, streamInfo, devices
    case savedIn(Song)

    var id: String {
        switch self {
        case .queue: return "queue"
        case .menu: return "menu"
        case .timer: return "timer"
        case .devices: return "devices"
        case .streamInfo: return "streamInfo"
        case .savedIn(let song): return "savedIn-\(song.id)"
        }
    }

    var heightRatio: CGFloat {
        switch self {
        case .queue, .menu, .savedIn: return 0.62
        case .timer, .devices: return 0.58
        case .streamInfo: return 0.55
        }
    }

    var expandedRatio: CGFloat? { self == .queue ? 0.94 : nil }
}

/// Schermi interi del lettore, uno alla volta.
enum PlayerCover: String, Identifiable {
    case lyrics, artwork
    var id: String { rawValue }
}
