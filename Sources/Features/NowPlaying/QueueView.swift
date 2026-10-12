import SwiftUI

/// Coda di riproduzione, aperta come tendina sopra la schermata di riproduzione.
///
/// Costruita a mano invece che con `List`: la lista di sistema, tenuta in
/// modalità di modifica per mostrare le maniglie, spegneva gli scorrimenti
/// laterali sulle righe e sforava il contenitore quando la tendina veniva
/// allargata. Qui il riordino passa dalla maniglia, e scorrendo una riga di
/// lato la si rimuove (sinistra) o la si sposta subito dopo (destra).
struct QueueView: View {

    /// Vero quando la lista è in cima; la tendina lo legge per decidere chi
    /// si prende il trascinamento verso il basso.
    @State private var isListAtTop = true

    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.sheetDismiss) private var dismiss

    @State private var isTimerPresented = false
    /// Modifica: accende la rimozione col segno meno accanto a ogni riga.
    @State private var isEditing = false
    /// Riga presa con la maniglia e suo spostamento verticale in corso.
    @State private var dragging: (index: Int, offset: CGFloat)?
    /// Cornice (nello spazio della tendina) della riga presa per riordinare.
    @State private var draggedFrame: CGRect?
    /// Sul Mac, la riga sotto il puntatore: mostra la "x" per toglierla.
    @State private var hoveredKey: Int?

    private var upcoming: [PlayQueue.Entry] { player.q.upcoming }

    private var manualUpcoming: [PlayQueue.Entry] { Array(upcoming.prefix(player.manualCount)) }
    private var sourceUpcoming: [PlayQueue.Entry] { upcoming.dropFirst(player.manualCount).filter { !$0.isAuto } }
    /// I brani di Autoplay, sempre in fondo.
    private var autoUpcoming: [PlayQueue.Entry] { upcoming.filter(\.isAuto) }

    /// Indice nella coda vera a partire dalla posizione nella lista "in arrivo".
    private func queueIndex(forUpcoming offset: Int) -> Int {
        player.currentIndex + 1 + offset
    }

    /// Altezza di una riga, per calcolare dove cade una riga trascinata.
    private let rowHeight: CGFloat = 62

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Theme.Metric.screenPadding)
                .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 0) {
                    // Dice alla tendina se la lista è in cima: solo allora il
                    // trascinamento verso il basso la chiude.
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ListTopKey.self,
                            value: proxy.frame(in: .named("queue.scroll")).minY >= -2
                        )
                    }
                    .frame(height: 0)
                    if let current = player.currentSong {
                        currentRow(current)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                        Divider()
                            .overlay(Theme.Color.divider)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.vertical, 6)
                    }

                    if !manualUpcoming.isEmpty {
                        sectionLabel(t("In arrivo"))
                        ForEach(Array(manualUpcoming.enumerated()), id: \.element.key) { offset, entry in
                            queueRow(entry, upcomingOffset: offset)
                        }
                    }

                    if !sourceUpcoming.isEmpty {
                        sectionLabel(sourceLabel)
                        ForEach(Array(sourceUpcoming.enumerated()), id: \.element.key) { sourceOffset, entry in
                            queueRow(entry, upcomingOffset: sourceOffset + player.manualCount)
                        }
                    }

                    if !autoUpcoming.isEmpty {
                        sectionLabel(t("Riproduzione automatica"))
                        ForEach(Array(autoUpcoming.enumerated()), id: \.element.key) { autoOffset, entry in
                            queueRow(entry, upcomingOffset: autoOffset + upcoming.count - autoUpcoming.count)
                        }
                    }

                    if upcoming.isEmpty && player.currentSong == nil {
                        EmptyStateView(
                            symbol: "list.bullet",
                            title: "La coda è vuota",
                            message: "Avvia un album o una playlist per riempirla."
                        )
                        .padding(.top, 40)
                    }

                    Color.clear.frame(height: 8)
                }
            }
            .coordinateSpace(name: "queue.scroll")
            // Il contenuto resta dentro la tendina anche quando la si allarga.
            .clipped()
            // Se il segnalatore in cima non c'è più, la lista pigra lo ha
            // scaricato perché è scorsa lontano: non è in cima.
            .onPreferenceChange(ListTopKey.self) { isListAtTop = $0 ?? false }
            .background(GeometryReader { proxy in
                let frame = proxy.frame(in: .global)
                // La colonna delle maniglie di riordino è della lista: un
                // trascinamento che parte lì sposta la riga, non la tendina.
                let handles = CGRect(x: frame.maxX - 72, y: frame.minY, width: 72, height: frame.height)
                Color.clear.preference(
                    key: SheetContentKey.self,
                    value: SheetContentState(isAtTop: isListAtTop, frame: frame, reservedZones: [handles])
                )
            })

            // sul Mac casuale, ripeti e timer stanno nella barra dei comandi
            if !Platform.isDesktop { bottomBar }
        }
        .coordinateSpace(name: "queue.sheet")
        .onPreferenceChange(DraggedRowFrameKey.self) { draggedFrame = $0 }
        // La riga presa per riordinare viene disegnata qui, sopra a tutto:
        // dentro la lista pigra `zIndex` non basta e la riga passava sotto
        // le vicine. Quella nella lista resta al suo posto, invisibile.
        .overlay(alignment: .topLeading) {
            if let dragging, let frame = draggedFrame, player.queue.indices.contains(dragging.index) {
                rowContent(player.queue[dragging.index])
                    .frame(width: frame.width, height: rowHeight)
                    .background(Theme.Color.surfaceHighlight)
                    .offset(x: frame.minX, y: frame.minY + dragging.offset)
                    .allowsHitTesting(false)
            }
        }
        .background(Theme.Color.sheet)
        .slideUpSheet(isPresented: $isTimerPresented, heightRatio: 0.58) {
            SleepTimerSheet()
        }
    }

    // MARK: Intestazione

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Coda")
                    .font(Typography.system(Platform.isDesktop ? 20 : 24, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .accessibilityIdentifier("queue.title")
                Text(t("In riproduzione da %@", player.context.title))
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if Platform.isDesktop {
                // le righe si tolgono con la "x" al passaggio: qui solo chiudere il pannello
                DesktopBarButton(symbol: "xmark", help: "Chiudi") { DesktopLayout.shared.panel = nil }
            } else {
                Button {
                    withAnimation(Theme.Motion.control) { isEditing.toggle() }
                } label: {
                    Text(isEditing ? "Fine" : "Modifica")
                        .font(Typography.system(14, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .background(Capsule().fill(Theme.Color.surfaceHighlight))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.96))
            }
        }
        .padding(.top, Platform.isDesktop ? 14 : 2)
    }

    private var sourceLabel: String {
        player.shuffleEnabled
            ? t("In ordine casuale da:")
            : t("In arrivo da: %@", player.context.title)
    }

    private func sectionLabel(_ text: String) -> some View {
        HStack(spacing: 6) {
            if player.shuffleEnabled, text == sourceLabel {
                Image(systemName: "shuffle").font(Typography.system(12, .semibold))
            }
            Text(text).font(Typography.system(13, .semibold))
        }
        .foregroundStyle(Theme.Color.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    // MARK: Righe

    /// Riga del brano in corso: non si riordina e porta il pulsante di riproduzione.
    private func currentRow(_ song: Song) -> some View {
        HStack(spacing: 12) {
            Artwork(coverArt: song.coverArt, size: Theme.Metric.rowArtwork)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if player.isPlaying { PlayingIndicator() }
                    Text(song.title)
                        .font(Typography.rowTitle)
                        .foregroundStyle(Theme.Color.accent)
                        .lineLimit(1)
                }
                Text(song.artist ?? "")
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle().fill(Theme.Color.textPrimary)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(Typography.system(15))
                        .foregroundStyle(Theme.Color.onLight)
                        .offset(x: player.isPlaying ? 0 : 1)
                }
                .frame(width: 34, height: 34)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.isPlaying ? "Metti in pausa" : "Riproduci")
        }
        .songContextMenu(song)
        .padding(.vertical, 6)
    }

    /// Riga di un brano in arrivo: maniglia per riordinare, meno in modifica,
    /// scorrimento laterale per rimuovere o anticipare.
    private func queueRow(_ entry: PlayQueue.Entry, upcomingOffset: Int) -> some View {
        let index = queueIndex(forUpcoming: upcomingOffset)
        let isDragged = dragging?.index == index

        return rowContent(entry.song, index: index, key: entry.key, isSuggested: entry.isSuggested)
            .frame(height: rowHeight)
            .background(Color.white.opacity(hoveredKey == entry.key ? 0.06 : 0))
            .contentShape(Rectangle())
            .desktopCursor(.hand)
            .onTapGesture { player.jump(to: index) }
            .songContextMenu(entry.song)
            .onHover { inside in
                guard Platform.isDesktop else { return }
                if inside { hoveredKey = entry.key } else if hoveredKey == entry.key { hoveredKey = nil }
            }
            .queueSwipe(
                onRemove: {
                    Haptics.impact()
                    withAnimation(Theme.Motion.control) {
                        player.remove(key: entry.key)
                    }
                },
                onPlayNext: {
                    Haptics.check()
                    withAnimation(Theme.Motion.control) {
                        player.moveUpcoming(from: upcomingOffset, to: 0)
                    }
                }
            )
            .opacity(isDragged ? 0 : 1)
            .background(GeometryReader { proxy in
                Color.clear.preference(
                    key: DraggedRowFrameKey.self,
                    value: isDragged ? proxy.frame(in: .named("queue.sheet")) : nil
                )
            })
    }

    /// Contenuto della riga; con `index` monta anche la maniglia di riordino,
    /// senza è la copia galleggiante che segue il dito.
    private func rowContent(_ song: Song, index: Int? = nil, key: Int? = nil, isSuggested: Bool = false) -> some View {
        HStack(spacing: 12) {
            if isEditing, let key {
                Button {
                    Haptics.impact()
                    withAnimation(Theme.Motion.control) {
                        player.remove(key: key)
                    }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(Typography.system(22))
                        .foregroundStyle(Theme.Color.error)
                }
                .buttonStyle(.hand)
                .transition(.scale.combined(with: .opacity))
            }

            Artwork(coverArt: song.coverArt, size: Theme.Metric.rowArtwork)

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    // un consiglio dello Smart Shuffle
                    if isSuggested {
                        Image(systemName: "sparkle")
                            .font(Typography.system(10, .bold))
                            .foregroundStyle(Theme.Color.accent)
                            .accessibilityLabel(t("Consigliato"))
                    }
                    Text(song.artist ?? "")
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if Platform.isDesktop, let key {
                Button { player.remove(key: key) } label: {
                    Image(systemName: "xmark")
                        .font(Typography.system(12, .semibold))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hand)
                .opacity(hoveredKey == key ? 1 : 0)
                .help(t("Rimuovi %@ dalla coda", song.title))
            }

            // Maniglia: si trascina per riordinare.
            Image(systemName: "line.3.horizontal")
                .font(Typography.system(18))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
                .desktopCursor(dragging == nil ? .grab : .grabbing)
                .gesture(reorderGesture(for: index))
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
    }

    /// Trascinando la maniglia la riga segue il dito e, al rilascio, si
    /// sposta di tante posizioni quante righe ha attraversato. Senza indice
    /// (copia galleggiante) il gesto non fa nulla.
    private func reorderGesture(for index: Int?) -> some Gesture {
        // Coordinate globali, obbligatorie: la riga si sposta sotto il dito e
        // in coordinate locali la traslazione veniva misurata rispetto alla
        // riga in movimento, con valori doppi e il gesto che si spezzava
        // dopo una riga.
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                guard let index else { return }
                if dragging == nil { Haptics.snap() }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    dragging = (index, value.translation.height)
                }
            }
            .onEnded { value in
                guard let index else { return }
                let steps = Int((value.translation.height / rowHeight).rounded())
                dragging = nil
                guard steps != 0 else { return }
                let lower = player.currentIndex + 1
                let upper = player.queue.count - 1
                let target = min(max(index + steps, lower), upper)
                guard target != index else { return }
                Haptics.snap()
                withAnimation(Theme.Motion.control) {
                    player.moveUpcoming(from: index - lower, to: target - lower)
                }
            }
    }

    // MARK: Pulsanti in fondo

    private var repeatTitle: String {
        switch player.repeatMode {
        case .off: return "Ripeti"
        case .all: return "Ripeti tutto"
        case .one: return "Ripeti uno"
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            QueueActionButton(symbol: "shuffle", title: "Casuale", isActive: player.shuffleEnabled) {
                Haptics.change()
                player.toggleShuffle()
            }
            QueueActionButton(
                symbol: player.repeatMode == .one ? "repeat.1" : "repeat",
                title: repeatTitle,
                isActive: player.repeatMode != .off
            ) {
                Haptics.change()
                player.cycleRepeatMode()
            }
            QueueActionButton(
                symbol: "timer",
                title: player.sleepTimer.map(\.title) ?? "Timer",
                isActive: player.sleepTimer != nil
            ) {
                isTimerPresented = true
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 10)
        .padding(.bottom, 34)
        .background(Theme.Color.sheet)
    }
}

/// Pulsante rettangolare dei comandi in fondo alla coda.
private struct QueueActionButton: View {

    let symbol: String
    let title: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(Typography.system(19))
                Text(t(title)).font(Typography.system(12, .medium)).lineLimit(1)
            }
            .foregroundStyle(isActive ? Theme.Color.accent : Theme.Color.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.Color.surfaceHighlight))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

/// Scorrimento laterale di una riga della coda.
///
/// La riga scivola di lato e scopre, dietro di sé, un pannello colorato con
/// l'icona dell'azione: rosso con il cestino a sinistra, d'accento con "subito
/// dopo" a destra. Il pannello sta sotto la riga e viene rivelato dal suo
/// movimento, come nelle liste di sistema: la versione precedente lo
/// disegnava sopra al testo, che restava visibile attraverso il colore.
private struct QueueSwipe: ViewModifier {

    let onRemove: () -> Void
    let onPlayNext: () -> Void

    /// Dito sulla riga: si azzera da solo anche se la lista si prende il tocco.
    @GestureState(initialValue: RowSwipe(), resetTransaction: Transaction(animation: Theme.Motion.sheet))
    private var drag: RowSwipe
    /// Uscita della riga verso sinistra dopo la rimozione.
    @State private var exit: CGFloat = 0

    private let threshold: CGFloat = 80

    private var offset: CGFloat { drag.dx + exit }

    func body(content: Content) -> some View {
        ZStack {
            // Pannelli d'azione, rivelati dal movimento della riga. Il
            // ritaglio sta solo qui: sull'intero contenitore tagliava anche la
            // riga mentre veniva trascinata in verticale per riordinarla.
            HStack(spacing: 0) {
                actionPanel(
                    color: Theme.Color.accent,
                    symbol: "text.line.first.and.arrowtriangle.forward",
                    alignment: .leading,
                    visibleWidth: max(0, offset)
                )
                Spacer(minLength: 0)
                actionPanel(
                    color: Color(hex: 0xE53935),
                    symbol: "trash",
                    alignment: .trailing,
                    visibleWidth: max(0, -offset)
                )
            }
            .clipped()

            // Niente sfondo pieno sulla riga: i pannelli occupano solo la
            // parte scoperta, e uno sfondo opaco nascondeva la riga vicina
            // mentre la si trascinava sopra per riordinare.
            content
                .offset(x: offset)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: RowSwipe.minimumDistance, coordinateSpace: .global)
                .updating($drag) { value, state, transaction in
                    transaction.disablesAnimations = true
                    state.update(with: value, threshold: threshold, resistBeyondThreshold: false)
                }
                .onEnded { value in
                    guard RowSwipe.endedHorizontally(value) else { return }
                    let dx = value.translation.width
                    if dx < -threshold {
                        // La riga esce del tutto verso sinistra e viene rimossa.
                        // Il gesto si azzera da solo: si riparte da dov'era.
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) { exit = dx }
                        withAnimation(.easeIn(duration: 0.18)) { exit = -600 }
                        Task {
                            try? await Task.sleep(for: .milliseconds(180))
                            onRemove()
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) { exit = 0 }
                        }
                    } else if dx > threshold {
                        onPlayNext()
                    }
                }
        )
    }

    /// Pannello colorato con l'icona centrata nella parte scoperta.
    private func actionPanel(color: Color, symbol: String, alignment: Alignment, visibleWidth: CGFloat) -> some View {
        color
            .frame(width: max(visibleWidth, 0))
            .overlay(alignment: alignment) {
                Image(systemName: symbol)
                    .font(Typography.system(18, .semibold))
                    .foregroundStyle(.white)
                    .frame(width: threshold)
                    .opacity(min(1, visibleWidth / 40))
            }
    }
}

private extension View {
    func queueSwipe(onRemove: @escaping () -> Void, onPlayNext: @escaping () -> Void) -> some View {
        modifier(QueueSwipe(onRemove: onRemove, onPlayNext: onPlayNext))
    }
}

/// La lista della coda segnala se è in cima; `nil` da chi non dichiara nulla,
/// così i fratelli non coprono il valore vero.
private struct ListTopKey: PreferenceKey {
    static var defaultValue: Bool? = nil
    static func reduce(value: inout Bool?, nextValue: () -> Bool?) {
        if let next = nextValue() { value = next }
    }
}

/// Cornice della riga presa per riordinare, `nil` da tutte le altre.
private struct DraggedRowFrameKey: PreferenceKey {
    static var defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let next = nextValue() { value = next }
    }
}
