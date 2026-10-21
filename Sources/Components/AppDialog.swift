import SwiftUI

extension View {
    /// Un avviso con le sue risposte. Sul telefono è quello di sistema; sul Mac
    /// una scheda dell'app al centro della finestra (webapp `ConfirmSheet.svelte`
    /// e `NamePrompt.svelte`). Si scrive come `.alert`.
    @ViewBuilder
    func appAlert<Actions: View, Message: View>(
        _ title: LocalizedStringKey,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: @escaping () -> Actions,
        @ViewBuilder message: @escaping () -> Message
    ) -> some View {
        if Platform.isDesktop {
            AppObjectsReader { objects in
                fullScreenCover(isPresented: isPresented) {
                    objects.inject(AppDialog(title: title, isPresented: isPresented, actions: actions, message: message))
                }
            }
            // la scheda compare da sé, come le tendine
            .transaction(value: isPresented.wrappedValue) { $0.disablesAnimations = true }
        } else {
            alert(title, isPresented: isPresented, actions: actions, message: message)
        }
    }

    func appAlert<Actions: View>(
        _ title: LocalizedStringKey,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: @escaping () -> Actions
    ) -> some View {
        appAlert(title, isPresented: isPresented, actions: actions) { EmptyView() }
    }
}

/// Le risposte dell'avviso aperto, per Invio ed Esc.
private final class DialogButtons {
    var cancel: (() -> Void)?
    var primary: (() -> Void)?
}

private struct AppDialog<Actions: View, Message: View>: View {

    let title: LocalizedStringKey
    @Binding var isPresented: Bool
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var message: () -> Message

    @State private var buttons = DialogButtons()
    @State private var isVisible = false

    var body: some View {
        ZStack {
            Color.black.opacity(isVisible ? 0.6 : 0).ignoresSafeArea()

            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text(title)
                        .font(Typography.system(18, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                    message()
                        .font(Typography.system(14))
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .multilineTextAlignment(.center)

                DialogLayout { actions() }
                    .buttonStyle(DialogButtonStyle(buttons: buttons) { isPresented = false })
                    .textFieldStyle(DialogFieldStyle())
                    .onSubmit { buttons.primary?() }
            }
            .padding(24)
            .frame(width: 380)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: 0x282828)))
            .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
            .scaleEffect(isVisible ? 1 : 0.98)
            .opacity(isVisible ? 1 : 0)
        }
        .presentationBackground(.clear)
        // Esc risponde "annulla" (o l'unica risposta che c'è)
        .background(Button("") { (buttons.cancel ?? buttons.primary)?() }.keyboardShortcut(.cancelAction).opacity(0))
        .onAppear { withAnimation(.easeOut(duration: 0.12)) { isVisible = true } }
    }
}

/// Una risposta: pillola bianca, col solo bordo quella che annulla. Ogni
/// risposta chiude l'avviso, come in quello di sistema.
private struct DialogButtonStyle: PrimitiveButtonStyle {

    let buttons: DialogButtons
    let close: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        let isCancel = configuration.role == .cancel
        let run = {
            configuration.trigger()
            close()
        }
        // Invio non conferma mai un'azione che non si annulla
        let _ = isCancel ? (buttons.cancel = run) : configuration.role == .destructive ? () : (buttons.primary = run)
        Button(action: run) {
            configuration.label
                .font(Typography.system(14, .bold))
                .foregroundStyle(isCancel ? Theme.Color.textPrimary : .black)
                .lineLimit(1)
                .padding(.horizontal, 24)
                .frame(height: 44)
                .background {
                    if isCancel {
                        Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1)
                    } else {
                        Capsule().fill(Color.white)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

/// Il campo dove si scrive un nome: prende subito il fuoco.
private struct DialogFieldStyle: TextFieldStyle {

    func _body(configuration: TextField<Self._Label>) -> some View {
        Field(field: configuration)
    }

    private struct Field: View {
        let field: TextField<DialogFieldStyle._Label>
        @FocusState private var isFocused: Bool

        var body: some View {
            field
                .textFieldStyle(.plain)
                .font(Typography.system(15))
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.accent)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.1)))
                .focused($isFocused)
                .onAppear { isFocused = true }
        }
    }
}

/// Il campo (se c'è) a tutta larghezza, sotto le risposte in fila al centro;
/// se non ci stanno, una sotto l'altra.
private struct DialogLayout: Layout {

    private let gap: CGFloat = 12

    private func rows(_ subviews: Subviews, _ width: CGFloat) -> [(views: [LayoutSubview], size: CGSize)] {
        // chi si allarga quanto gli si dà è il campo, gli altri sono risposte
        let isField: (LayoutSubview) -> Bool = { $0.sizeThatFits(.init(width: 10_000, height: nil)).width > 5_000 }
        var out: [(views: [LayoutSubview], size: CGSize)] = subviews.filter(isField).map {
            ([$0], CGSize(width: width, height: $0.sizeThatFits(.init(width: width, height: nil)).height))
        }
        let buttons = subviews.filter { !isField($0) }
        let sizes = buttons.map { $0.sizeThatFits(.unspecified) }
        let total = sizes.reduce(0) { $0 + $1.width } + gap * CGFloat(max(0, buttons.count - 1))
        if total <= width {
            if !buttons.isEmpty { out.append((buttons, CGSize(width: total, height: sizes.map(\.height).max() ?? 0))) }
        } else {
            out += zip(buttons, sizes).map { ([$0], $1) }
        }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 332
        let rows = rows(subviews, width)
        return CGSize(width: width, height: rows.reduce(0) { $0 + $1.size.height } + gap * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, bounds.width) {
            var x = bounds.midX - row.size.width / 2
            for view in row.views {
                let size = row.views.count == 1 ? row.size : view.sizeThatFits(.unspecified)
                view.place(at: CGPoint(x: x, y: y), proposal: .init(size))
                x += size.width + gap
            }
            y += row.size.height + gap
        }
    }
}
