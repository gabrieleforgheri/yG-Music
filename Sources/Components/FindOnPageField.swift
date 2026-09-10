import SwiftUI

/// Barra di ricerca interna a una pagina di dettaglio.
/// Nell'originale non sta in un menu: compare tirando giù la pagina già aperta,
/// e scompare tornando in cima con il campo vuoto.
struct FindOnPageField: View {

    @Binding var text: String
    var onDismiss: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.Color.textPrimary)

            TextField(
                "",
                text: $text,
                prompt: Text("Cerca in questa pagina").foregroundStyle(Theme.Color.textPrimary.opacity(0.75))
            )
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.Color.textPrimary)
            .tint(Theme.Color.textPrimary)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .focused($isFocused)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                .accessibilityLabel("Cancella la ricerca")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(0.16))
        )
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.bottom, 8)
        .transition(.opacity)
        .onAppear { isFocused = true }
        .onDisappear { onDismiss() }
    }
}

/// Regola comune di comparsa della barra di ricerca nelle pagine di dettaglio.
/// Restituisce lo stato aggiornato in base a quanto è stata tirata la pagina.
enum FindOnPageReveal {

    /// Quanto va tirata giù la pagina prima che la barra compaia.
    static let pullThreshold: CGFloat = 70

    /// Decide se la barra deve essere visibile dopo un cambio di scorrimento.
    static func shouldReveal(isRevealed: Bool, scrollOffset: CGFloat, hasText: Bool) -> Bool {
        if !isRevealed {
            return scrollOffset < -pullThreshold
        }
        // Resta aperta finché c'è del testo; altrimenti si richiude appena si
        // torna a scorrere verso il basso.
        return hasText || scrollOffset < 30
    }
}
