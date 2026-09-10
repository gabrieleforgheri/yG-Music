import SwiftUI

/// Foglio aperto dalla voce "Crea" della barra inferiore.
/// L'originale elenca playlist, Blend, Jam e podcast: qui resta la playlist,
/// l'unica cosa che una libreria personale può davvero creare.
struct CreateSheet: View {

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var navigator: Navigator
    @Environment(\.dismiss) private var dismiss

    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            VStack(spacing: 0) {
                Text("Inizia a creare")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .padding(.top, 24)
                    .padding(.bottom, 20)

                CreateOptionRow(
                    symbol: "music.note.list",
                    title: "Playlist",
                    detail: "Raccogli i brani che vuoi, nell'ordine che vuoi."
                ) {
                    isNaming = true
                }

                Spacer(minLength: 0)
            }
        }
        .presentationDetents([.height(220)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Color.base)
        .alert("Dai un nome alla playlist", isPresented: $isNaming) {
            TextField("Le mie canzoni", text: $name)
            Button("Annulla", role: .cancel) { name = "" }
            Button("Crea") {
                let chosen = name.trimmingCharacters(in: .whitespaces)
                name = ""
                guard !chosen.isEmpty else { return }
                Task {
                    let created = await library.createPlaylist(named: chosen)
                    dismiss()
                    // La playlist appena creata si apre subito, come nell'originale.
                    if let created {
                        navigator.open(.playlist(id: created.id, name: created.name))
                    }
                }
            }
        }
    }
}

private struct CreateOptionRow: View {

    let symbol: String
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().fill(Theme.Color.surfaceHighlight)
                    Image(systemName: symbol)
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                    Text(detail)
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
