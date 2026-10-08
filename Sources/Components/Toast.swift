import SwiftUI

/// Avviso breve in basso, uno alla volta: il nuovo sostituisce il vecchio.
/// Con un'azione (di solito "Annulla") resta 5 secondi invece di 2,6.
@MainActor
final class ToastCenter: ObservableObject {

    static let shared = ToastCenter()

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let actionTitle: String?
        let action: (() -> Void)?

        static func == (a: Item, b: Item) -> Bool { a.id == b.id }
    }

    @Published private(set) var current: Item?
    private var hideTask: Task<Void, Never>?

    /// `text` e `actionTitle` vanno già tradotti.
    func show(_ text: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        let item = Item(text: text, actionTitle: action == nil ? nil : (actionTitle ?? t("Annulla|undo")), action: action)
        withAnimation(Theme.Motion.control) { current = item }
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(action == nil ? 2.6 : 5))
            guard !Task.isCancelled else { return }
            self?.dismiss(item)
        }
    }

    func dismiss(_ item: Item? = nil) {
        guard item == nil || item == current else { return }
        withAnimation(Theme.Motion.control) { current = nil }
    }

    func runAction() {
        guard let item = current else { return }
        dismiss(item)
        item.action?()
    }
}

/// Scorciatoia per mostrare un avviso da qualsiasi punto.
@MainActor
func toast(_ text: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
    ToastCenter.shared.show(text, actionTitle: actionTitle, action: action)
}

struct ToastView: View {

    @ObservedObject private var center = ToastCenter.shared

    var body: some View {
        if let item = center.current {
            HStack(spacing: 12) {
                Text(item.text)
                    .font(Typography.system(14, .semibold))
                    .foregroundStyle(Theme.Color.onLight)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let title = item.actionTitle {
                    Button(title) { center.runAction() }
                        .font(Typography.system(14, .bold))
                        .foregroundStyle(Theme.Color.onLight)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: Theme.Metric.cardRadius).fill(Theme.Color.textPrimary))
            .padding(.horizontal, Theme.Metric.miniPlayerInset)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(item.id)
            .accessibilityAddTraits(.isStaticText)
        }
    }
}
