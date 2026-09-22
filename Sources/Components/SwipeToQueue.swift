import SwiftUI

/// Scorrimento laterale su una riga per accodare il brano.
///
/// Verso destra accoda, verso sinistra mette subito dopo il brano in corso.
/// Lo stato del trascinamento sta in un `@GestureState` (vedi `RowSwipe`):
/// così la riga torna sempre al suo posto, anche quando la lista si prende il
/// tocco a metà strada.
struct SwipeToQueue: ViewModifier {

    @EnvironmentObject private var player: PlayerEngine

    let song: Song

    @GestureState(initialValue: RowSwipe(), resetTransaction: Transaction(animation: Theme.Motion.sheet))
    private var drag: RowSwipe
    /// Spostamento breve dopo il rilascio, per confermare l'azione.
    @State private var settle: CGFloat = 0

    /// Quanto va trascinata la riga perché l'azione scatti.
    private let threshold: CGFloat = 64

    private var offset: CGFloat { drag.dx + settle }

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .leading) { leadingHint }
            .background(alignment: .trailing) { trailingHint }
            // La distanza minima è più alta di quella dello scorrimento della
            // lista (circa 10 punti): così un movimento verticale lo prende la
            // lista, e questo gesto parte solo quando lo scorrimento ha già
            // rinunciato perché il dito va di lato. Con una distanza più bassa
            // il gesto partiva per primo e la lista, sotto un dito vero,
            // smetteva di scorrere sulle righe.
            .simultaneousGesture(
                DragGesture(minimumDistance: RowSwipe.minimumDistance, coordinateSpace: .global)
                    .updating($drag) { value, state, transaction in
                        transaction.disablesAnimations = true
                        state.update(with: value, threshold: threshold, resistBeyondThreshold: true)
                    }
                    .onEnded(handleEnd)
            )
            .onChange(of: song.id) { _, _ in settle = 0 }
    }

    private func handleEnd(_ value: DragGesture.Value) {
        guard RowSwipe.endedHorizontally(value) else { return }
        let dx = value.translation.width
        let flick = value.predictedEndTranslation.width
        guard abs(dx) >= threshold || abs(flick) >= threshold * 2 else { return }

        if dx > 0 {
            player.addToQueue([song])
        } else {
            player.playNext([song])
        }
        Haptics.check()
        // Il gesto si azzera da solo con animazione; la riga resta un attimo
        // sulla soglia a confermare, poi rientra.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { settle = (dx > 0 ? 1 : -1) * threshold }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(Theme.Motion.sheet) { settle = 0 }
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
