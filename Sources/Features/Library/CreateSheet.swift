import SwiftUI

/// Cosa si può creare. Nell'originale l'elenco comprende anche playlist
/// collaborative, Blend, Jam e cartelle: qui restano le voci che una libreria
/// personale su Navidrome può davvero produrre.
enum CreateOption: String, CaseIterable, Identifiable {
    case playlist
    case publicPlaylist
    case genreMix

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .playlist: return "music.note"
        case .publicPlaylist: return "globe"
        case .genreMix: return "sparkles"
        }
    }

    var title: String {
        switch self {
        case .playlist: return "Playlist"
        case .publicPlaylist: return "Playlist pubblica"
        case .genreMix: return "Mix da un genere"
        }
    }

    var detail: String {
        switch self {
        case .playlist: return "Crea una playlist con i tuoi brani"
        case .publicPlaylist: return "Visibile agli altri utenti del server"
        case .genreMix: return "Una selezione pescata dalla tua libreria"
        }
    }
}

/// Elenco delle voci di creazione, condiviso fra la scheda della barra
/// inferiore e la tendina del più nella libreria.
struct CreateOptionsList: View {

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var navigator: Navigator

    /// Chiamata prima di aprire una destinazione, per chiudere il contenitore.
    var onDismiss: () -> Void
    /// Righe separate da una riga sottile: è la resa della scheda della barra.
    var showsDividers: Bool = false

    @State private var namingOption: CreateOption?
    @State private var name = ""

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(CreateOption.allCases.enumerated()), id: \.element.id) { index, option in
                CreateOptionRow(option: option) { choose(option) }

                if showsDividers, index < CreateOption.allCases.count - 1 {
                    Divider()
                        .overlay(Theme.Color.divider)
                        .padding(.leading, 82)
                }
            }
        }
        .appAlert(
            "Dai un nome alla playlist",
            isPresented: Binding(
                get: { namingOption != nil },
                set: { if !$0 { namingOption = nil; name = "" } }
            )
        ) {
            TextField("Le mie canzoni", text: $name)
            Button("Annulla", role: .cancel) {
                namingOption = nil
                name = ""
            }
            Button("Crea") { create() }
        }
    }

    private func choose(_ option: CreateOption) {
        switch option {
        case .playlist, .publicPlaylist:
            namingOption = option
        case .genreMix:
            onDismiss()
            navigator.open(.mix(Mix(
                id: "discovery",
                title: t("Scoperta"),
                subtitle: t("Brani pescati da tutta la tua libreria"),
                source: .discovery,
                coverArt: nil,
                tintHex: 0x1E3264
            )))
        }
    }

    private func create() {
        let chosen = name.trimmingCharacters(in: .whitespaces)
        let option = namingOption
        namingOption = nil
        name = ""
        guard !chosen.isEmpty else { return }

        Task {
            let created = await library.createPlaylist(named: chosen)
            onDismiss()
            guard let created else { return }
            // Una playlist pubblica va segnalata al server subito dopo la creazione.
            if option == .publicPlaylist {
                try? await library.client?.renamePlaylist(created.id, to: created.name, isPublic: true)
                await library.refresh()
            }
            navigator.open(.playlist(id: created.id, name: created.name))
        }
    }
}

/// Riga con il tondo grigio dell'icona, titolo in grassetto e descrizione sotto.
struct CreateOptionRow: View {

    let option: CreateOption
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().fill(Theme.Color.textPrimary.opacity(0.12))
                    Image(systemName: option.symbol)
                        .font(Typography.system(20))
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                .frame(width: 50, height: 50)

                VStack(alignment: .leading, spacing: 2) {
                    Text(t(option.title))
                        .font(Typography.system(17, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                    Text(t(option.detail))
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
    }
}

/// Tendina del più nella libreria: stesse voci, presentate dal basso come
/// tutto il resto dell'app.
struct CreateSheet: View {

    @Environment(\.sheetDismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            VStack(spacing: 0) {
                CreateOptionsList(onDismiss: { dismiss() })
                Spacer(minLength: 0)
            }
            .padding(.top, 10)
        }
    }
}

/// Scheda "Crea" della barra inferiore: una card che sale da sotto e resta
/// sopra la barra, mentre il resto della pagina si oscura.
struct CreatePanel: View {

    @Binding var isOpen: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
                .opacity(isOpen ? 0.6 : 0)
                .ignoresSafeArea()
                .onTapGesture { close() }
                .allowsHitTesting(isOpen)

            if isOpen {
                CreateOptionsList(onDismiss: { close() }, showsDividers: true)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.Color.surfaceHighlight)
                    )
                    .padding(.horizontal, 8)
                    // Lascia scoperta la barra inferiore, che resta in primo piano.
                    .padding(.bottom, Theme.Metric.tabBarHeight + 18)
                    // Entra scivolando da sotto e si ritira allo stesso modo.
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .move(edge: .bottom).combined(with: .opacity)
                    ))
            }
        }
        .animation(Theme.Motion.sheet, value: isOpen)
    }

    private func close() {
        withAnimation(Theme.Motion.sheet) { isOpen = false }
    }
}
