import SwiftUI

/// Scorrimento laterale su una riga per accodare il brano.
///
/// Verso destra accoda, verso sinistra mette subito dopo il brano in corso.
///
/// Il gesto decide una volta sola, ai primi punti di movimento, se il dito sta
/// andando di lato o in verticale. Se è verticale si arrende per tutto il
/// resto del tocco e lascia scorrere la lista. Una versione precedente
/// rivalutava a ogni evento: uno scorrimento un po' inclinato spostava la
/// riga di lato, e la cella riciclata da LazyVStack ripartiva spostata,
/// lasciando i buchi nella lista.
struct SwipeToQueue: ViewModifier {

    @EnvironmentObject private var player: PlayerEngine

    let song: Song

    @State private var offset: CGFloat = 0
    /// Esito della decisione presa all'inizio del tocco.
    @State private var decision: Decision = .undecided

    private enum Decision { case undecided, horizontal, vertical }

    /// Quanto va trascinata la riga perché l'azione scatti.
    private let threshold: CGFloat = 64
    /// Fascia lungo il bordo sinistro riservata al ritorno indietro.
    private let edgeReserve: CGFloat = 28
    /// Strada minima prima di decidere la direzione.
    private let decisionDistance: CGFloat = 10

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .leading) { leadingHint }
            .background(alignment: .trailing) { trailingHint }
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged(handleChange)
                    .onEnded(handleEnd)
            )
            // Riga riusata per un altro brano: nessuno stato deve sopravvivere.
            .onChange(of: song.id) { _, _ in reset() }
            .onDisappear { reset() }
    }

    private func handleChange(_ value: DragGesture.Value) {
        let dx = value.translation.width
        let dy = value.translation.height

        switch decision {
        case .vertical:
            return
        case .undecided:
            guard value.startLocation.x > edgeReserve else {
                decision = .vertical
                return
            }
            let travelled = hypot(dx, dy)
            guard travelled >= decisionDistance else { return }
            // Nettamente più di lato che in verticale, altrimenti è uno scroll.
            decision = abs(dx) > abs(dy) * 2 ? .horizontal : .vertical
            guard decision == .horizontal else { return }
            fallthrough
        case .horizontal:
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                offset = abs(dx) > threshold
                    ? (dx < 0 ? -threshold - (abs(dx) - threshold) * 0.25
                              : threshold + (dx - threshold) * 0.25)
                    : dx
            }
        }
    }

    private func handleEnd(_ value: DragGesture.Value) {
        defer { decision = .undecided }
        guard decision == .horizontal else { return }
        let dx = value.translation.width
        let flick = value.predictedEndTranslation.width
        guard abs(dx) >= threshold || abs(flick) >= threshold * 2 else {
            withAnimation(Theme.Motion.sheet) { offset = 0 }
            return
        }
        if dx > 0 {
            player.addToQueue([song])
        } else {
            player.playNext([song])
        }
        Haptics.check()
        withAnimation(.easeOut(duration: 0.12)) { offset = (dx > 0 ? 1 : -1) * threshold }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(Theme.Motion.sheet) { offset = 0 }
        }
    }

    private func reset() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { offset = 0 }
        decision = .undecided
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
