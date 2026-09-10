import SwiftUI

/// Testo del brano. Quando è sincronizzato, la riga corrente resta in evidenza
/// e la lista scorre da sola, come nella schermata dei testi originale.
struct LyricsView: View {

    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    let song: Song
    let lyric: LyricsPayload.Lyric
    let tint: Color

    private var lines: [LyricsPayload.Line] { lyric.line ?? [] }
    private var isSynced: Bool { lyric.synced == true && lines.contains { $0.start != nil } }

    /// Indice della riga che corrisponde al momento in riproduzione.
    private var activeIndex: Int? {
        guard isSynced else { return nil }
        let milliseconds = Int(player.elapsed * 1000)
        return lines.lastIndex { ($0.start ?? 0) <= milliseconds }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                tint.ignoresSafeArea()

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                                Text(line.value.isEmpty ? " " : line.value)
                                    .font(.system(size: 24, weight: .bold))
                                    .foregroundStyle(
                                        activeIndex == nil || index <= (activeIndex ?? 0)
                                            ? Color.white
                                            : Color.white.opacity(0.45)
                                    )
                                    .id(index)
                                    .onTapGesture {
                                        if let start = line.start {
                                            player.seek(to: Double(start) / 1000)
                                        }
                                    }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 32)
                    }
                    .onChange(of: activeIndex) { _, index in
                        guard let index else { return }
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(index, anchor: .center)
                        }
                    }
                }
            }
            .navigationTitle(song.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Chiudi") { dismiss() }
                        .font(Typography.button)
                        .foregroundStyle(.white)
                }
            }
            .toolbarBackground(tint, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .presentationBackground(tint)
    }
}
