import SwiftUI

/// Scorrimento laterale su una riga per accodare il brano.
///
/// Le liste dell'app sono impilate a mano, non `List`, quindi le azioni di
/// scorrimento di sistema non sono disponibili: il gesto è ricostruito qui.
/// Verso destra accoda, verso sinistra mette subito dopo il brano in corso.
///
/// Un gesto SwiftUI puro. Una versione con riconoscitore UIKit lasciava
/// righe spostate e buchi nelle liste quando LazyVStack riciclava le celle,
/// perché il riconoscitore restava agganciato alla vista sbagliata.
struct SwipeToQueue: ViewModifier {

    @EnvironmentObject private var player: PlayerEngine

    let song: Song

    @State private var offset: CGFloat = 0
    /// Vero appena il gesto è stato riconosciuto come orizzontale.
    @State private var isTracking = false

    /// Quanto va trascinata la riga perché l'azione scatti.
    private let threshold: CGFloat = 64
    /// Fascia lungo il bordo sinistro riservata al ritorno indietro.
    private let edgeReserve: CGFloat = 28

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .leading) { leadingHint }
            .background(alignment: .trailing) { trailingHint }
            .simultaneousGesture(
                DragGesture(minimumDistance: 18, coordinateSpace: .global)
                    .onChanged { value in
                        // Il bordo sinistro è del ritorno indietro.
                        if !isTracking {
                            guard value.startLocation.x > edgeReserve else { return }
                            // Parte solo se il movimento è nettamente orizzontale.
                            guard abs(value.translation.width) > abs(value.translation.height) * 1.8 else { return }
                            isTracking = true
                        }
                        let raw = value.translation.width
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            offset = abs(raw) > threshold
                                ? (raw < 0 ? -threshold - (abs(raw) - threshold) * 0.25
                                           : threshold + (raw - threshold) * 0.25)
                                : raw
                        }
                    }
                    .onEnded { value in
                        defer { isTracking = false }
                        guard isTracking else { return }
                        let travelled = value.translation.width
                        let flick = value.predictedEndTranslation.width
                        guard abs(travelled) >= threshold || abs(flick) >= threshold * 2 else {
                            withAnimation(Theme.Motion.sheet) { offset = 0 }
                            return
                        }
                        if travelled > 0 {
                            player.addToQueue([song])
                        } else {
                            player.playNext([song])
                        }
                        Haptics.check()
                        confirm(direction: travelled > 0 ? 1 : -1)
                    }
            )
            // La riga torna sempre al suo posto quando la cella viene riusata.
            .onChange(of: song.id) { _, _ in
                offset = 0
                isTracking = false
            }
    }

    private func confirm(direction: CGFloat) {
        withAnimation(.easeOut(duration: 0.12)) { offset = direction * threshold }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(Theme.Motion.sheet) { offset = 0 }
        }
    }

    @ViewBuilder
    private var leadingHint: some View {
        if offset > 4 {
            Image(systemName: "text.line.last.and.arrowtriangle.forward")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.Color.accent)
                .padding(.leading, 8)
                .opacity(min(1, offset / threshold))
        }
    }

    @ViewBuilder
    private var trailingHint: some View {
        if offset < -4 {
            Image(systemName: "text.line.first.and.arrowtriangle.forward")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.Color.accent)
                .padding(.trailing, 8)
                .opacity(min(1, -offset / threshold))
        }
    }
}

extension View {
    /// Accoda il brano scorrendo la riga di lato.
    func swipeToQueue(_ song: Song) -> some View {
        modifier(SwipeToQueue(song: song))
    }
}
