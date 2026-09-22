import SwiftUI

/// Chiude una schermata a tutto schermo scorrendo dal bordo sinistro.
///
/// Le presentazioni a schermo intero non hanno il ritorno indietro di sistema:
/// senza questo, la ricerca in lista o la modifica di una playlist si
/// chiudevano solo dal pulsante.
struct EdgeSwipeToDismiss: ViewModifier {

    @Environment(\.dismiss) private var dismiss
    /// Chiusura propria della schermata, se ne ha una animata.
    var onDismiss: (() -> Void)? = nil

    @State private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .simultaneousGesture(
                DragGesture(minimumDistance: 10, coordinateSpace: .global)
                    .onChanged { value in
                        // Solo dal bordo, e solo verso destra.
                        guard value.startLocation.x < 32, value.translation.width > 0 else { return }
                        offset = value.translation.width
                    }
                    .onEnded { value in
                        guard value.startLocation.x < 32 else { return }
                        if value.translation.width > 80 || value.predictedEndTranslation.width > 160 {
                            if let onDismiss { onDismiss() } else { dismiss() }
                        } else {
                            withAnimation(Theme.Motion.sheet) { offset = 0 }
                        }
                    }
            )
    }
}

extension View {
    /// Chiusura con lo scorrimento dal bordo sinistro.
    func edgeSwipeToDismiss(onDismiss: (() -> Void)? = nil) -> some View {
        modifier(EdgeSwipeToDismiss(onDismiss: onDismiss))
    }
}
