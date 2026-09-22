import SwiftUI

/// Ricerca dentro una lista di brani (playlist, album, preferiti).
///
/// Nell'originale non è una barra che si infila nella pagina: è una schermata a
/// sé, con fondo nero, campo grigio e Annulla in alto, e i risultati che
/// scorrono sotto la tastiera. Così il campo resta in cima e non sale mai
/// sopra la tastiera.
struct FindInListView: View {

    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    let title: String
    let songs: [Song]
    let context: PlaybackContext
    /// Nelle liste di un album le righe non mostrano la copertina.
    var rowStyle: SongRow.Style = .artwork

    @State private var query = ""
    @State private var songMenuTarget: Song?
    @FocusState private var isFocused: Bool
    @State private var isVisible = false

    private var results: [Song] {
        guard !query.isEmpty else { return songs }
        return songs.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || ($0.artist ?? "").localizedCaseInsensitiveContains(query)
                || ($0.album ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        ZStack {
            Theme.Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                if results.isEmpty {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: "Nessun brano trovato",
                        message: "Nessun risultato per \"\(query)\"."
                    )
                    .padding(.top, 60)
                    Spacer(minLength: 0)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, song in
                                SongRow(
                                    song: song,
                                    style: rowStyle,
                                    isCurrent: player.currentSong?.id == song.id,
                                    onTap: {
                                        player.play(songs: results, startAt: index, context: context)
                                        close()
                                    },
                                    onMenu: { songMenuTarget = song }
                                )
                                .padding(.horizontal, Theme.Metric.screenPadding)
                                .swipeToQueue(song)
                            }
                        }
                        .padding(.top, 4)
                        .padding(.bottom, MainTabView.bottomContentInset)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
        }
        .edgeSwipeToDismiss(onDismiss: close)
        // La tastiera copre i risultati senza spingere nulla.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .opacity(isVisible ? 1 : 0)
        .offset(y: isVisible ? 0 : 24)
        // Sfondo della presentazione trasparente: comparsa e chiusura sono
        // la dissolvenza della schermata stessa, sopra la pagina che resta
        // visibile sotto. Con lo sfondo di sistema Annulla tagliava di netto.
        .presentationBackground(.clear)
        .slideUpSheet(item: $songMenuTarget, heightRatio: 0.62) { SongActionSheet(song: $0) }
        .onAppear {
            withAnimation(.easeOut(duration: 0.22)) { isVisible = true }
            // La tastiera arriva appena la schermata è visibile.
            Task {
                try? await Task.sleep(for: .milliseconds(120))
                isFocused = true
            }
        }
    }

    /// Dissolvenza in uscita, poi cade la presentazione senza animazione di
    /// sistema (la schermata è già invisibile).
    private func close() {
        isFocused = false
        withAnimation(.easeIn(duration: 0.18)) {
            isVisible = false
        }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { dismiss() }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Color.textSecondary)

                TextField(
                    "",
                    text: $query,
                    prompt: Text(t(title)).foregroundStyle(Theme.Color.textSecondary)
                )
                .font(.system(size: 15))
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.accent)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFocused)

                if !query.isEmpty {
                    Button {
                        query = ""
                        isFocused = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                    .accessibilityLabel("Cancella la ricerca")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Capsule().fill(Theme.Color.surfaceHighlight))

            Button("Annulla") { close() }
                .font(.system(size: 16))
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }
}
