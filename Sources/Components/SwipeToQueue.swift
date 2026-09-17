import SwiftUI

/// Scorrimento laterale su una riga per accodare il brano.
///
/// Le liste dell'app sono impilate a mano, non `List`, quindi le azioni di
/// scorrimento di sistema non sono disponibili: il gesto è ricostruito qui.
/// Verso destra accoda, verso sinistra mette subito dopo il brano in corso.
struct SwipeToQueue: ViewModifier {

    @EnvironmentObject private var player: PlayerEngine

    let song: Song

    @State private var offset: CGFloat = 0
    /// Vero mentre si mostra la conferma, prima che la riga torni al suo posto.
    @State private var isConfirming = false

    /// Quanto va trascinata la riga perché l'azione scatti.
    private let threshold: CGFloat = 78

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .leading) { leadingHint }
            .background(alignment: .trailing) { trailingHint }
            .gesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { value in
                        // Solo i movimenti orizzontali: gli altri restano allo
                        // scorrimento della lista.
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.6 else { return }
                        // Oltre la soglia la riga si fa dura, per far sentire il limite.
                        let raw = value.translation.width
                        offset = abs(raw) > threshold
                            ? (raw < 0 ? -threshold - (abs(raw) - threshold) * 0.25
                                       : threshold + (raw - threshold) * 0.25)
                            : raw
                    }
                    .onEnded { value in
                        let travelled = value.translation.width
                        guard abs(travelled) > abs(value.translation.height) * 1.6,
                              abs(travelled) >= threshold
                        else {
                            withAnimation(Theme.Motion.sheet) { offset = 0 }
                            return
                        }

                        if travelled > 0 {
                            player.addToQueue([song])
                        } else {
                            player.playNext([song])
                        }
                        Haptics.check()
                        confirm()
                    }
            )
            .animation(.interactiveSpring(response: 0.22), value: offset)
    }

    /// La riga si spinge fino in fondo e poi rientra: si vede che è stato fatto.
    private func confirm() {
        isConfirming = true
        withAnimation(.easeOut(duration: 0.12)) {
            offset = offset > 0 ? threshold : -threshold
        }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(Theme.Motion.sheet) { offset = 0 }
            isConfirming = false
        }
    }

    /// Segno che compare scorrendo verso destra: in coda.
    @ViewBuilder
    private var leadingHint: some View {
        if offset > 4 {
            HStack(spacing: 6) {
                Image(systemName: "text.line.last.and.arrowtriangle.forward")
                Text("In coda")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.Color.accent)
            .padding(.leading, 6)
            .opacity(min(1, offset / threshold))
        }
    }

    /// Segno che compare scorrendo verso sinistra: subito dopo.
    @ViewBuilder
    private var trailingHint: some View {
        if offset < -4 {
            HStack(spacing: 6) {
                Text("Subito dopo")
                    .font(.system(size: 12, weight: .semibold))
                Image(systemName: "text.line.first.and.arrowtriangle.forward")
            }
            .foregroundStyle(Theme.Color.accent)
            .padding(.trailing, 6)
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
