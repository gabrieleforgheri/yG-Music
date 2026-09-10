import SwiftUI

/// Coda di riproduzione: brano in corso in cima, poi "In arrivo" riordinabile.
struct QueueView: View {

    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    @State private var isEditing = false

    private var upcoming: [Song] {
        guard player.queue.indices.contains(player.currentIndex + 1) else { return [] }
        return Array(player.queue[(player.currentIndex + 1)...])
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.Color.base.ignoresSafeArea()

                List {
                    if let current = player.currentSong {
                        Section {
                            SongRow(
                                song: current,
                                style: .queue,
                                isCurrent: true,
                                showsMenu: false,
                                onTap: {}
                            )
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 0, leading: Theme.Metric.screenPadding, bottom: 0, trailing: Theme.Metric.screenPadding))
                        } header: {
                            queueHeader("In riproduzione")
                        }
                    }

                    if !upcoming.isEmpty {
                        Section {
                            ForEach(Array(upcoming.enumerated()), id: \.element.id) { offset, song in
                                SongRow(
                                    song: song,
                                    style: .queue,
                                    showsMenu: false,
                                    onTap: { player.jump(to: player.currentIndex + 1 + offset) }
                                )
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 0, leading: Theme.Metric.screenPadding, bottom: 0, trailing: Theme.Metric.screenPadding))
                            }
                            .onDelete { offsets in
                                player.removeFromQueue(at: IndexSet(offsets.map { player.currentIndex + 1 + $0 }))
                            }
                            .onMove { source, destination in
                                let base = player.currentIndex + 1
                                player.moveInQueue(
                                    from: IndexSet(source.map { base + $0 }),
                                    to: base + destination
                                )
                            }
                        } header: {
                            queueHeader("In arrivo da \(player.context.title)")
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, .constant(isEditing ? .active : .inactive))

                if upcoming.isEmpty && player.currentSong == nil {
                    EmptyStateView(
                        symbol: "list.bullet",
                        title: "La coda è vuota",
                        message: "Avvia un album o una playlist per riempirla."
                    )
                }
            }
            .navigationTitle("Coda")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(isEditing ? "Fine" : "Modifica") {
                        withAnimation { isEditing.toggle() }
                    }
                    .font(Typography.button)
                    .foregroundStyle(Theme.Color.textPrimary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Chiudi") { dismiss() }
                        .font(Typography.button)
                        .foregroundStyle(Theme.Color.textPrimary)
                }
            }
            .toolbarBackground(Theme.Color.base, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .presentationBackground(Theme.Color.base)
    }

    private func queueHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.Color.textSecondary)
            .textCase(nil)
            .padding(.leading, Theme.Metric.screenPadding - 20)
    }
}
