import SwiftUI

/// Coda di riproduzione, aperta come foglio sopra la schermata di riproduzione.
/// In cima il brano in corso, sotto quelli in arrivo, riordinabili trascinando
/// la maniglia; in fondo i due pulsanti Casuale e Timer.
struct QueueView: View {

    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    @State private var isTimerPresented = false
    /// Come nell'originale la coda si apre a metà schermo e si tira su per allargarla.
    @State private var detent: PresentationDetent = .fraction(0.55)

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
            Theme.Color.surface.ignoresSafeArea()

            list

            bottomBar
        }
        .presentationDetents([.fraction(0.55), .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Color.surface)
        .presentationCornerRadius(14)
        .confirmationDialog("Timer di spegnimento", isPresented: $isTimerPresented, titleVisibility: .visible) {
            ForEach(SleepTimerOption.all) { option in
                Button(option.title) { player.setSleepTimer(option) }
            }
            if player.sleepTimer != nil {
                Button("Disattiva il timer", role: .destructive) { player.setSleepTimer(nil) }
            }
            Button("Annulla", role: .cancel) {}
        }
    }

    // MARK: Lista

    private var list: some View {
        List {
            Section {
                if let current = player.currentSong {
                    currentRow(current)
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
                            onTap: { player.jump(to: queueIndex(forUpcoming: offset)) }
                        )
                        .deleteDisabled(true)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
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
        VStack(alignment: .leading, spacing: 2) {
            Text("Coda")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.Color.textPrimary)
            Text("In riproduzione da \(player.context.title)")
                .font(Typography.subtitle)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .textCase(nil)
        .padding(.bottom, 10)
        .padding(.top, 4)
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
        .padding(.top, 12)
        .padding(.bottom, 4)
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

    // MARK: Pulsanti in fondo

    private var bottomBar: some View {
        HStack(spacing: 12) {
            QueueActionButton(
                symbol: "shuffle",
                title: "Casuale",
                isActive: player.shuffleEnabled
            ) {
                player.shuffleEnabled.toggle()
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
        .padding(.bottom, 10)
        // Fondo pieno: senza, le righe della coda si vedrebbero dietro i pulsanti.
        .background(
            LinearGradient(
                colors: [Theme.Color.surface.opacity(0), Theme.Color.surface, Theme.Color.surface],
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
