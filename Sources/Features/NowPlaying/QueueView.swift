import SwiftUI

/// Coda di riproduzione, aperta come foglio sopra la schermata di riproduzione.
/// In cima il brano in corso, sotto quelli in arrivo, riordinabili trascinando
/// la maniglia; in fondo i due pulsanti Casuale e Timer.
struct QueueView: View {

    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    @State private var isTimerPresented = false
    /// La coda si riordina trascinando; il pulsante Modifica accende le maniglie.
    @State private var isEditing = false

    private var upcoming: [Song] {
        guard player.queue.indices.contains(player.currentIndex + 1) else { return [] }
        return Array(player.queue[(player.currentIndex + 1)...])
    }

    /// Indice nella coda vera a partire dalla posizione nella lista "in arrivo".
    private func queueIndex(forUpcoming offset: Int) -> Int {
        player.currentIndex + 1 + offset
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.Color.sheet.ignoresSafeArea()

            list

            bottomBar
        }
        .slideUpSheet(isPresented: $isTimerPresented, heightRatio: 0.58) {
            SleepTimerSheet()
        }
    }

    // MARK: Lista

    private var list: some View {
        List {
            Section {
                if let current = player.currentSong {
                    VStack(spacing: 0) {
                        currentRow(current)
                        Divider()
                            .overlay(Theme.Color.divider)
                            .padding(.top, 6)
                    }
                    .queueRowStyle()
                }
            } header: {
                header
            }

            if !upcoming.isEmpty {
                Section {
                    ForEach(Array(upcoming.enumerated()), id: \.element.id) { offset, song in
                        SongRow(
                            song: song,
                            style: .queue,
                            showsMenu: false,
                            onTap: {
                                Haptics.tap()
                                player.jump(to: queueIndex(forUpcoming: offset))
                            }
                        )
                        .deleteDisabled(!isEditing)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                Haptics.impact()
                                player.removeFromQueue(at: IndexSet(integer: queueIndex(forUpcoming: offset)))
                            } label: {
                                Label("Rimuovi", systemImage: "minus.circle")
                            }
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                player.removeFromQueue(at: IndexSet(integer: queueIndex(forUpcoming: offset)))
                            } label: {
                                Label("Rimuovi dalla coda", systemImage: "minus.circle")
                            }
                        }
                        .queueRowStyle()
                    }
                    .onMove { source, destination in
                        let base = player.currentIndex + 1
                        player.moveInQueue(
                            from: IndexSet(source.map { base + $0 }),
                            to: base + destination
                        )
                    }
                    .background(ReorderFeedback().frame(width: 0, height: 0))
                } header: {
                    sourceLabel
                }
            }

            // Spazio per non finire sotto i pulsanti in fondo.
            Color.clear
                .frame(height: 92)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))
        .overlay {
            if player.currentSong == nil {
                EmptyStateView(
                    symbol: "list.bullet",
                    title: "La coda è vuota",
                    message: "Avvia un album o una playlist per riempirla."
                )
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Coda")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                Text("In riproduzione da \(player.context.title)")
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                Haptics.tap()
                withAnimation(Theme.Motion.control) { isEditing.toggle() }
            } label: {
                Text(isEditing ? "Fine" : "Modifica")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(Capsule().fill(Theme.Color.surfaceHighlight))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.96))
        }
        .textCase(nil)
        .padding(.bottom, 8)
        .padding(.top, 2)
        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Metric.screenPadding, bottom: 0, trailing: Theme.Metric.screenPadding))
    }

    /// "In arrivo da…" oppure, con la riproduzione casuale attiva,
    /// l'etichetta con l'icona dello shuffle come nell'originale.
    private var sourceLabel: some View {
        HStack(spacing: 6) {
            if player.shuffleEnabled {
                Image(systemName: "shuffle")
                    .font(.system(size: 12, weight: .semibold))
            }
            Text(player.shuffleEnabled ? "In ordine casuale da:" : "In arrivo da: \(player.context.title)")
                .font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(Theme.Color.textSecondary)
        .textCase(nil)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Metric.screenPadding, bottom: 0, trailing: Theme.Metric.screenPadding))
    }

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
                Haptics.impact()
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle().fill(Theme.Color.textPrimary)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.black)
                        .offset(x: player.isPlaying ? 0 : 1)
                }
                .frame(width: 34, height: 34)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(player.isPlaying ? "Metti in pausa" : "Riproduci")
        }
        .padding(.vertical, 6)
        .moveDisabled(true)
        .deleteDisabled(true)
    }

    private var repeatTitle: String {
        switch player.repeatMode {
        case .off: return "Ripeti"
        case .all: return "Ripeti tutto"
        case .one: return "Ripeti uno"
        }
    }

    // MARK: Pulsanti in fondo

    private var bottomBar: some View {
        HStack(spacing: 10) {
            QueueActionButton(
                symbol: "shuffle",
                title: "Casuale",
                isActive: player.shuffleEnabled
            ) {
                Haptics.change()
                player.shuffleEnabled.toggle()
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
                Haptics.tap()
                isTimerPresented = true
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 10)
        .padding(.bottom, 10)
        // Fondo pieno: senza, le righe della coda si vedrebbero dietro i pulsanti.
        .background(
            LinearGradient(
                colors: [Theme.Color.sheet.opacity(0), Theme.Color.sheet, Theme.Color.sheet],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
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
                Image(systemName: symbol)
                    .font(.system(size: 19))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? Theme.Color.accent : Theme.Color.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.Color.surfaceHighlight)
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

private extension View {
    /// Righe senza sfondo né separatori, allineate ai margini di pagina.
    func queueRowStyle() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(
                top: 0,
                leading: Theme.Metric.screenPadding,
                bottom: 0,
                trailing: Theme.Metric.screenPadding
            ))
    }
}
