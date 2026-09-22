import SwiftUI

/// Stato di un trascinamento laterale su una riga che vive dentro una lista.
///
/// Va tenuto in un `@GestureState`, non in un `@State`: quando lo scorrimento
/// della lista si prende il tocco, SwiftUI annulla il gesto della riga senza
/// chiamare `onEnded`, e uno `@State` resterebbe fermo sull'ultimo valore. È
/// così che le righe restavano spostate e le liste mostravano i buchi:
/// sul simulatore, col mouse, il tocco non viene mai annullato e il difetto
/// non si vedeva. Un `@GestureState` torna da solo al valore iniziale in
/// ogni caso, annullamento compreso.
///
/// La direzione si decide una volta sola dopo i primi punti di strada: se il
/// dito va in verticale la riga non si muove più per tutto il tocco.
struct RowSwipe: Equatable {

    enum Decision { case undecided, horizontal, vertical }

    var decision: Decision = .undecided
    /// Spostamento laterale da applicare alla riga.
    var dx: CGFloat = 0

    /// Strada minima prima di decidere la direzione.
    static let decisionDistance: CGFloat = 10
    /// Distanza minima del gesto: oltre quella dello scorrimento della lista,
    /// perché sia la lista a scegliere per prima se il dito va in verticale.
    static let minimumDistance: CGFloat = 25
    /// Fascia lungo il bordo sinistro riservata al ritorno indietro.
    static let edgeReserve: CGFloat = 28

    /// Aggiorna lo stato con un nuovo punto del trascinamento.
    /// `resist` addolcisce il movimento oltre la soglia d'azione.
    mutating func update(with value: DragGesture.Value, threshold: CGFloat, resistBeyondThreshold: Bool) {
        let dx = value.translation.width
        let dy = value.translation.height

        switch decision {
        case .vertical:
            return
        case .undecided:
            guard value.startLocation.x > Self.edgeReserve else {
                decision = .vertical
                return
            }
            guard hypot(dx, dy) >= Self.decisionDistance else { return }
            // Nettamente più di lato che in verticale, altrimenti è uno scroll.
            decision = abs(dx) > abs(dy) * 2 ? .horizontal : .vertical
            guard decision == .horizontal else { return }
            fallthrough
        case .horizontal:
            guard resistBeyondThreshold, abs(dx) > threshold else {
                self.dx = dx
                return
            }
            let beyond = (abs(dx) - threshold) * 0.25
            self.dx = dx < 0 ? -threshold - beyond : threshold + beyond
        }
    }

    /// Vero se, a fine tocco, il movimento è stato un vero scorrimento laterale.
    static func endedHorizontally(_ value: DragGesture.Value) -> Bool {
        value.startLocation.x > edgeReserve
            && abs(value.translation.width) > abs(value.translation.height) * 2
            && abs(value.translation.width) >= decisionDistance
    }
}
