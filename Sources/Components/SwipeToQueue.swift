import SwiftUI

/// Scorrimento laterale su una riga per accodare il brano.
///
/// Le liste dell'app sono impilate a mano, non `List`, quindi le azioni di
/// scorrimento di sistema non sono disponibili: il gesto è ricostruito qui.
/// Verso destra accoda, verso sinistra mette subito dopo il brano in corso.
///
/// Il riconoscitore vive nella stessa gerarchia della riga, senza viste
/// sovrapposte: una versione precedente metteva una vista trasparente sopra
/// la riga e i tocchi non arrivavano più al brano.
struct SwipeToQueue: ViewModifier {

    @EnvironmentObject private var player: PlayerEngine

    let song: Song

    @State private var offset: CGFloat = 0

    /// Quanto va trascinata la riga perché l'azione scatti.
    private let threshold: CGFloat = 64

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .leading) { leadingHint }
            .background(alignment: .trailing) { trailingHint }
            .background {
                // La vista del riconoscitore sta DIETRO la riga e non ha
                // dimensione visibile: riceve solo i movimenti che il
                // riconoscitore stesso decide di prendere, mai i tocchi.
                HorizontalPanAttacher(
                    onChange: { translation in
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

/// Aggancia un riconoscitore di scorrimento orizzontale alla vista che
/// contiene la riga, senza mettersi in mezzo ai tocchi.
///
/// Al primo disegno sale di un livello e attacca il riconoscitore alla vista
/// UIKit che ospita la riga. Il riconoscitore parte solo su movimenti
/// nettamente orizzontali, non dal bordo sinistro (che è del ritorno), e
/// fallisce subito sui movimenti verticali così la lista scorre.
private struct HorizontalPanAttacher: UIViewRepresentable {

    let onChange: (CGFloat) -> Void
    let onEnd: (CGFloat) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        DispatchQueue.main.async {
            context.coordinator.attach(from: view)
        }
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
        private weak var host: UIView?
        private var recognizer: UIPanGestureRecognizer?

        /// Fascia lungo il bordo sinistro riservata al ritorno indietro.
        private let edgeReserve: CGFloat = 28

        init(onChange: @escaping (CGFloat) -> Void, onEnd: @escaping (CGFloat) -> Void) {
            self.onChange = onChange
            self.onEnd = onEnd
        }

        /// Il riconoscitore va sulla vista che contiene la riga, non su
        /// quella invisibile: così riceve i movimenti della riga intera.
        func attach(from anchor: UIView) {
            guard recognizer == nil, let target = anchor.superview else { return }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            // I tocchi semplici non devono essere ritardati né assorbiti.
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            target.addGestureRecognizer(pan)
            recognizer = pan
            host = target
        }

        deinit {
            if let recognizer, let host { host.removeGestureRecognizer(recognizer) }
        }

        @objc func handle(_ pan: UIPanGestureRecognizer) {
            let x = pan.translation(in: pan.view).x
            switch pan.state {
            case .changed: onChange(x)
            case .ended: onEnd(x)
            case .cancelled, .failed: onEnd(0)
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
            let startInWindow = pan.location(in: nil).x - pan.translation(in: nil).x
            if startInWindow < edgeReserve { return false }
            let velocity = pan.velocity(in: view)
            return abs(velocity.x) > abs(velocity.y) * 1.8
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIScreenEdgePanGestureRecognizer
        }
    }
}

extension View {
    /// Accoda il brano scorrendo la riga di lato.
    func swipeToQueue(_ song: Song) -> some View {
        modifier(SwipeToQueue(song: song))
    }
}
