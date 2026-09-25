import SwiftUI

/// Segno di salvataggio di un brano: più cerchiato quando non è salvato,
/// spunta piena d'accento quando lo è.
///
/// Il passaggio fra i due simboli è animato e accompagnato dal ritorno tattile,
/// come ogni aggiunta alla libreria nell'originale.
struct SaveToggleButton: View {

    let isSaved: Bool
    var size: CGFloat = 22
    /// Colore del più: sopra le tinte del lettore va passato quello del lettore.
    var tint: Color = Theme.Color.textSecondary
    /// Chiamata quando il brano non è ancora salvato.
    var onSave: () -> Void
    /// Chiamata toccando la spunta di un brano già salvato.
    var onOpenSaved: () -> Void

    @State private var pulse = false

    var body: some View {
        Button {
            if isSaved {
                // Aprire l'elenco delle playlist non è un'azione da segnalare.
                onOpenSaved()
            } else {
                Haptics.check()
                onSave()
            }
        } label: {
            Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                .font(Typography.system(size))
                .foregroundStyle(isSaved ? Theme.Color.accent : tint)
                .contentTransition(.symbolEffect(.replace.offUp))
                .scaleEffect(pulse ? 1.25 : 1)
                .frame(width: size + 12, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onChange(of: isSaved) { _, saved in
            guard saved else { return }
            // Piccolo rimbalzo alla conferma: si gonfia e torna alla misura.
            withAnimation(.spring(response: 0.22, dampingFraction: 0.5)) { pulse = true }
            Task {
                try? await Task.sleep(for: .milliseconds(160))
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { pulse = false }
            }
        }
        .accessibilityLabel(isSaved ? "Salvato: mostra le playlist" : "Aggiungi ai brani che ti piacciono")
    }
}
