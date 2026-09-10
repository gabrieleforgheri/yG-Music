import SwiftUI
import UIKit

/// Ritorno tattile del riordino delle liste.
///
/// SwiftUI non emette alcun feedback quando si trascina una riga: il sistema lo
/// fa solo nelle tabelle di UIKit. Qui si osserva il riconoscitore di
/// trascinamento della lista e si riproduce la stessa sequenza dell'iPhone:
/// uno scatto quando la riga viene presa, uno più tenue a ogni scavalcamento,
/// e uno alla riconsegna.
struct ReorderFeedback: UIViewRepresentable {

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        DispatchQueue.main.async {
            context.coordinator.attach(from: view)
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        private weak var observed: UIGestureRecognizer?
        private var isDragging = false
        private var lastStep: CGFloat = 0

        /// Cerca la collection view che contiene questa vista e ne osserva
        /// il riconoscitore di riordino.
        func attach(from view: UIView) {
            var candidate: UIView? = view.superview
            while let current = candidate {
                if let collection = current as? UICollectionView {
                    observe(collection.gestureRecognizers)
                    return
                }
                if let table = current as? UITableView {
                    observe(table.gestureRecognizers)
                    return
                }
                candidate = current.superview
            }
        }

        private func observe(_ recognizers: [UIGestureRecognizer]?) {
            // Il riordino usa un riconoscitore di pressione prolungata.
            guard let recognizer = recognizers?.first(where: { $0 is UILongPressGestureRecognizer })
            else { return }
            observed = recognizer
            recognizer.addTarget(self, action: #selector(handle(_:)))
        }

        @objc private func handle(_ recognizer: UIGestureRecognizer) {
            switch recognizer.state {
            case .began:
                isDragging = true
                lastStep = recognizer.location(in: recognizer.view).y
                Haptics.snap()
            case .changed:
                guard isDragging else { return }
                let position = recognizer.location(in: recognizer.view).y
                // Un tocco a ogni riga scavalcata, non a ogni pixel percorso.
                if abs(position - lastStep) > 44 {
                    lastStep = position
                    Haptics.change()
                }
            case .ended, .cancelled, .failed:
                guard isDragging else { return }
                isDragging = false
                Haptics.snap()
            default:
                break
            }
        }
    }
}
