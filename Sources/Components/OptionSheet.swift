import SwiftUI

/// Foglio di scelta dal basso, con l'opzione attiva nel colore d'accento e la spunta.
/// Nell'originale ogni scelta arriva così, mai come finestra al centro dello schermo.
struct OptionSheet<Option: Identifiable & Equatable>: View {

    @Environment(\.sheetDismiss) private var dismiss

    let title: String
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Text(t(title))
                    .font(Typography.system(13, .bold))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.top, 18)
                    .padding(.bottom, 10)

                ForEach(options) { option in
                    Button {
                        Haptics.change()
                        selection = option
                        dismiss()
                    } label: {
                        HStack {
                            Text(t(label(option)))
                                .font(Typography.system(17))
                                .foregroundStyle(option == selection ? Theme.Color.accent : Theme.Color.textPrimary)
                            Spacer(minLength: 8)
                            if option == selection {
                                Image(systemName: "checkmark")
                                    .font(Typography.system(15, .semibold))
                                    .foregroundStyle(Theme.Color.accent)
                            }
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .frame(height: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 12)

                Button {
                    dismiss()
                } label: {
                    Text("Annulla")
                        .font(Typography.system(16, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 8)
            }
        }
    }
}

/// Tendina di ordinamento: la voce scelta e il verso, crescente o decrescente.
struct SortSheet<Option: Identifiable & Equatable>: View {

    @Environment(\.sheetDismiss) private var dismiss

    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option
    @Binding var isDescending: Bool

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Text("Ordina per")
                    .font(Typography.system(13, .bold))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.top, 18)
                    .padding(.bottom, 8)

                ForEach(options) { option in
                    Button {
                        Haptics.change()
                        // Ritoccare la voce già scelta inverte il verso.
                        if option == selection {
                            isDescending.toggle()
                        } else {
                            selection = option
                        }
                        dismiss()
                    } label: {
                        HStack {
                            Text(t(label(option)))
                                .font(Typography.system(17))
                                .foregroundStyle(option == selection ? Theme.Color.accent : Theme.Color.textPrimary)
                            Spacer(minLength: 8)
                            if option == selection {
                                Image(systemName: isDescending ? "arrow.down" : "arrow.up")
                                    .font(Typography.system(14, .semibold))
                                    .foregroundStyle(Theme.Color.accent)
                            }
                        }
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .frame(height: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Text("Tocca di nuovo la voce scelta per invertire l'ordine.")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.top, 10)

                Spacer(minLength: 0)
            }
        }
    }
}
