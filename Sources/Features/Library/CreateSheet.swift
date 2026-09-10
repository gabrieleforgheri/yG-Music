import SwiftUI

/// Scheda "Crea": una card che sale da sotto e resta sopra la barra inferiore,
/// mentre il resto della pagina si oscura. Nell'originale il "+" della barra
/// diventa una X bianca finché la scheda è aperta.
struct CreatePanel: View {

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var navigator: Navigator

    @Binding var isOpen: Bool

    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
                .opacity(isOpen ? 0.6 : 0)
                .ignoresSafeArea()
                .onTapGesture { close() }
                .allowsHitTesting(isOpen)

            if isOpen {
                card
                    .padding(.horizontal, 8)
                    // Lascia scoperta la barra inferiore, che resta in primo piano.
                    .padding(.bottom, Theme.Metric.tabBarHeight + 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Theme.Motion.sheet, value: isOpen)
        .alert("Dai un nome alla playlist", isPresented: $isNaming) {
            TextField("Le mie canzoni", text: $name)
            Button("Annulla", role: .cancel) { name = "" }
            Button("Crea") { create() }
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            CreateOptionRow(
                symbol: "music.note",
                title: "Playlist",
                detail: "Crea una playlist con i tuoi brani"
            ) {
                isNaming = true
            }

            Divider()
                .overlay(Theme.Color.divider)
                .padding(.leading, 82)

            CreateOptionRow(
                symbol: "sparkles",
                title: "Mix da un genere",
                detail: "Una selezione pescata da un genere della tua libreria"
            ) {
                close()
                navigator.open(.mix(Mix(
                    id: "discovery",
                    title: "Scoperta",
                    subtitle: "Brani pescati da tutta la tua libreria",
                    source: .discovery,
                    coverArt: nil,
                    tintHex: 0x1E3264
                )))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.Color.surfaceHighlight)
        )
    }

    private func create() {
        let chosen = name.trimmingCharacters(in: .whitespaces)
        name = ""
        guard !chosen.isEmpty else { return }
        Task {
            let created = await library.createPlaylist(named: chosen)
            close()
            // La playlist appena creata si apre subito, come nell'originale.
            if let created {
                navigator.open(.playlist(id: created.id, name: created.name))
            }
        }
    }

    private func close() {
        withAnimation(Theme.Motion.sheet) { isOpen = false }
    }
}

/// Riga della scheda: tondo grigio con l'icona, titolo in grassetto, descrizione sotto.
private struct CreateOptionRow: View {

    let symbol: String
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.12))
                    Image(systemName: symbol)
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                .frame(width: 50, height: 50)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                    Text(detail)
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
