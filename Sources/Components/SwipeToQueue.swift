import SwiftUI

/// Scorrimento laterale su una riga per accodare il brano.
///
/// Le liste dell'app sono impilate a mano, non `List`, quindi le azioni di
/// scorrimento di sistema non sono disponibili: il gesto è ricostruito qui.
/// Verso destra accoda, verso sinistra mette subito dopo il brano in corso.
///
/// Il gesto è un riconoscitore UIKit, non un `DragGesture`: solo così può
/// cedere il passo al ritorno dal bordo sinistro e allo scorrimento verticale
/// della lista invece di rubarli, che è quello che faceva la versione precedente.
struct SwipeToQueue: ViewModifier {

    @EnvironmentObject private var player: PlayerEngine

    let song: Song

    @State private var offset: CGFloat = 0
    /// Verso dell'ultimo scorrimento andato a buon fine, per il segno.
    @State private var lastDirection: CGFloat = 0

    /// Quanto va trascinata la riga perché l'azione scatti.
    private let threshold: CGFloat = 64

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .leading) { leadingHint }
            .background(alignment: .trailing) { trailingHint }
            .overlay {
                HorizontalPanRecognizer(
                    onChange: { translation in
                        // Oltre la soglia la riga si fa dura, per far sentire il limite.
                        offset = abs(translation) > threshold
                            ? (translation < 0 ? -threshold - (abs(translation) - threshold) * 0.25
                                               : threshold + (translation - threshold) * 0.25)
                            : translation
                    },
                    onEnd: { translation in
                        guard abs(translation) >= threshold else {
                            withAnimation(Theme.Motion.sheet) { offset = 0 }
                            return
                        }
                        if translation > 0 {
                            player.addToQueue([song])
                        } else {
                            player.playNext([song])
                        }
                        Haptics.check()
                        confirm(direction: translation > 0 ? 1 : -1)
                    }
                )
            }
    }

    /// La riga si spinge fino in fondo e poi rientra: si vede che è stato fatto.
    private func confirm(direction: CGFloat) {
        lastDirection = direction
        withAnimation(.easeOut(duration: 0.12)) { offset = direction * threshold }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(Theme.Motion.sheet) { offset = 0 }
        }
    }

    /// Solo l'icona: il testo affollava la riga.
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

/// Riconoscitore di scorrimento orizzontale che sa convivere con gli altri.
///
/// Parte solo se il movimento è chiaramente orizzontale e non comincia dal
/// bordo sinistro dello schermo, che spetta al ritorno indietro. Fallisce in
/// fretta quando il movimento è verticale, così la lista scorre senza attriti.
private struct HorizontalPanRecognizer: UIViewRepresentable {

    let onChange: (CGFloat) -> Void
    let onEnd: (CGFloat) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = PassThroughView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        context.coordinator.recognizer = pan
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.onEnd = onEnd
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange, onEnd: onEnd)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        var onChange: (CGFloat) -> Void
        var onEnd: (CGFloat) -> Void
        weak var recognizer: UIPanGestureRecognizer?

        /// Larghezza della fascia lungo il bordo sinistro riservata al ritorno.
        private let edgeReserve: CGFloat = 28

        init(onChange: @escaping (CGFloat) -> Void, onEnd: @escaping (CGFloat) -> Void) {
            self.onChange = onChange
            self.onEnd = onEnd
        }

        @objc func handle(_ pan: UIPanGestureRecognizer) {
            let x = pan.translation(in: pan.view).x
            switch pan.state {
            case .changed:
                onChange(x)
            case .ended:
                onEnd(x)
            case .cancelled, .failed:
                onEnd(0)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view
            else { return false }

            // Il bordo sinistro è del ritorno indietro.
            let startInWindow = pan.location(in: nil).x - pan.translation(in: nil).x
            if startInWindow < edgeReserve { return false }

            // Deve essere un movimento nettamente orizzontale.
            let velocity = pan.velocity(in: view)
            return abs(velocity.x) > abs(velocity.y) * 1.8
        }

        /// Non si sovrappone né allo scorrimento verticale né al ritorno.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            false
        }

        /// Il ritorno dal bordo ha sempre la precedenza.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIScreenEdgePanGestureRecognizer
        }
    }

    /// Lascia passare i tocchi che non sono suoi, così la riga sotto riceve tap
    /// e pressioni prolungate come prima.
    final class PassThroughView: UIView {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // La vista esiste solo per il riconoscitore: i tocchi semplici
            // vanno alla riga sottostante.
            guard let event, event.type == .touches else { return nil }
            return super.hitTest(point, with: event)
        }
    }
}

extension View {
    /// Accoda il brano scorrendo la riga di lato.
    func swipeToQueue(_ song: Song) -> some View {
        modifier(SwipeToQueue(song: song))
    }
}
