import SwiftUI
import UIKit

/// Riconoscitore di trascinamento dal bordo sinistro dello schermo.
///
/// Usa `UIScreenEdgePanGestureRecognizer`, lo stesso tipo del ritorno
/// indietro di sistema, così i due si accordano da soli: il ritorno vince
/// quando c'è una pagina da cui tornare, questo quando si è alla radice.
struct EdgeOpenRecognizer: UIViewRepresentable {

    let isEnabled: Bool
    /// (traslazione, terminato, traslazione prevista)
    let onUpdate: (CGFloat, Bool, CGFloat) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        // La vista non deve coprire nulla: il riconoscitore va sulla finestra.
        view.isUserInteractionEnabled = false
        DispatchQueue.main.async { context.coordinator.attach(from: view) }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onUpdate = onUpdate
        context.coordinator.recognizer?.isEnabled = isEnabled
    }

    func makeCoordinator() -> Coordinator { Coordinator(onUpdate: onUpdate) }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        var onUpdate: (CGFloat, Bool, CGFloat) -> Void
        var recognizer: UIScreenEdgePanGestureRecognizer?
        private weak var host: UIView?

        init(onUpdate: @escaping (CGFloat, Bool, CGFloat) -> Void) {
            self.onUpdate = onUpdate
        }

        func attach(from anchor: UIView) {
            guard recognizer == nil, let window = anchor.window else { return }
            let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handle(_:)))
            edge.edges = .left
            edge.delegate = self
            window.addGestureRecognizer(edge)
            recognizer = edge
            host = window
        }

        deinit {
            if let recognizer, let host { host.removeGestureRecognizer(recognizer) }
        }

        @objc private func handle(_ pan: UIScreenEdgePanGestureRecognizer) {
            let x = pan.translation(in: pan.view).x
            let velocity = pan.velocity(in: pan.view).x
            switch pan.state {
            case .changed:
                onUpdate(x, false, x + velocity * 0.15)
            case .ended, .cancelled, .failed:
                onUpdate(x, true, x + velocity * 0.15)
            default:
                break
            }
        }

        /// Parte solo alla radice: se c'è una pagina da cui tornare, il
        /// riconoscitore di ritorno del controller di navigazione ha la priorità.
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            !hasNavigationDepth(in: gestureRecognizer.view)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            // Il ritorno indietro delle pagine interne ha la precedenza.
            other is UIScreenEdgePanGestureRecognizer && other !== gestureRecognizer
        }

        /// Cerca un controller di navigazione con più di una pagina.
        private func hasNavigationDepth(in view: UIView?) -> Bool {
            guard let window = view as? UIWindow ?? view?.window else { return false }
            return findNavigation(in: window.rootViewController).contains { $0.viewControllers.count > 1 }
        }

        private func findNavigation(in controller: UIViewController?) -> [UINavigationController] {
            guard let controller else { return [] }
            var found: [UINavigationController] = []
            if let nav = controller as? UINavigationController { found.append(nav) }
            for child in controller.children { found += findNavigation(in: child) }
            if let presented = controller.presentedViewController { found += findNavigation(in: presented) }
            return found
        }
    }
}
