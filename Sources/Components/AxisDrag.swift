import SwiftUI

/// Trascinamento la cui direzione si decide una volta sola.
///
/// Da tenere in un `@GestureState`, così si azzera da solo anche quando il
/// tocco viene annullato da uno scorrimento o da un altro riconoscitore
/// (un `@State` in quel caso resta appeso all'ultimo valore, e la vista
/// rimane spostata). Due gesti che osservano lo stesso tocco e usano la
/// stessa regola arrivano alla stessa decisione: uno agisce, l'altro tace.
struct AxisDrag: Equatable {

    enum Axis { case undecided, horizontal, vertical }

    var axis: Axis = .undecided
    var translation: CGSize = .zero
    /// Vero se il tocco è iniziato in una condizione in cui il gesto non deve
    /// agire (per esempio con la pagina già scorsa): resta muto fino alla fine.
    var isSuppressed = false

    /// Strada minima prima di decidere.
    static let decisionDistance: CGFloat = 10

    /// Spostamento verticale, valido solo se la direzione decisa è quella.
    var vertical: CGFloat { axis == .vertical && !isSuppressed ? translation.height : 0 }
    /// Spostamento orizzontale, valido solo se la direzione decisa è quella.
    var horizontal: CGFloat { axis == .horizontal && !isSuppressed ? translation.width : 0 }

    mutating func update(with value: DragGesture.Value) {
        if axis == .undecided {
            axis = Self.axis(of: value)
        }
        translation = value.translation
    }

    /// Direzione di un tocco; `undecided` finché la strada è troppo corta.
    /// Un dito vero non va mai dritto: basta che una componente prevalga.
    static func axis(of value: DragGesture.Value) -> Axis {
        let dx = abs(value.translation.width)
        let dy = abs(value.translation.height)
        guard hypot(dx, dy) >= decisionDistance else { return .undecided }
        return dx > dy * 1.2 ? .horizontal : .vertical
    }
}
