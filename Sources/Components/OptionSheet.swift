import SwiftUI

/// Foglio di scelta dal basso, con l'opzione attiva in verde e la spunta.
/// Nell'originale ogni scelta arriva così, mai come finestra al centro dello schermo.
struct OptionSheet<Option: Identifiable & Equatable>: View {

    @Environment(\.dismiss) private var dismiss

    let title: String
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.top, 18)
                    .padding(.bottom, 10)

                ForEach(options) { option in
                    Button {
                        selection = option
                        dismiss()
                    } label: {
                        HStack {
                            Text(label(option))
                                .font(.system(size: 17))
                                .foregroundStyle(option == selection ? Theme.Color.accent : Theme.Color.textPrimary)
                            Spacer(minLength: 8)
                            if option == selection {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 15, weight: .semibold))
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
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 8)
            }
        }
        .presentationDetents([.height(CGFloat(options.count) * 50 + 150)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Color.base)
        .presentationCornerRadius(14)
    }
}
