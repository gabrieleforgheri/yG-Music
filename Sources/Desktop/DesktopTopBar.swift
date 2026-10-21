import SwiftUI

/// La barra in alto sul Mac, come Spotify desktop (webapp `DesktopTop.svelte`):
/// le frecce indietro e avanti, al centro Home e il campo di ricerca, a destra
/// Novità e l'avatar con le voci che sul telefono stanno nel menu laterale.
/// Scrivendo nel campo si passa alla pagina Cerca; il bottone a destra del
/// campo sfoglia i generi. Il logo della webapp qui non c'è: al suo posto
/// stanno i tre bottoni della finestra.
struct DesktopTopBar: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var connectivity: Connectivity
    @ObservedObject private var layout = DesktopLayout.shared
    @ObservedObject private var news = NewsStore.shared

    @State private var isAccountOpen = false
    /// Dove sta l'avatar nella finestra: la tendina si apre lì sotto.
    @State private var accountFrame = CGRect.zero

    @FocusState private var isFieldFocused: Bool
    @State private var isFieldHovered = false
    /// Le ricerche recenti nella tendina sotto il campo, lette quando ci si entra.
    @State private var recents: [RecentSearchItem] = []

    var body: some View {
        ZStack {
            HStack(spacing: 8) {
                // i bottoni rossi, gialli e verdi della finestra
                Color.clear.frame(width: 72)
                arrow("chevron.left", help: "Indietro", isEnabled: layout.canGoBack) { layout.back() }
                arrow("chevron.right", help: "Avanti", isEnabled: layout.canGoForward) { layout.goForward() }
                Spacer(minLength: 0)
                if session.isRuscello, !connectivity.isOffline { bell }
                account
            }

            HStack(spacing: 8) {
                DesktopRoundButton(
                    symbol: layout.isHome ? "house.fill" : "house",
                    isOn: layout.isHome, help: "Home"
                ) { layout.home() }
                field
            }
        }
        .padding(.horizontal, 8)
        .onChange(of: layout.query) { _, text in
            if !text.isEmpty {
                layout.showsRecents = false
                layout.showSearch()
            }
        }
        .onChange(of: layout.focusSearch) { _, _ in isFieldFocused = true }
        .onChange(of: isFieldFocused) { _, focused in
            if focused {
                recents = SearchViewModel.storedRecents()
                layout.showsRecents = layout.query.trimmingCharacters(in: .whitespaces).isEmpty
            } else {
                layout.showsRecents = false
            }
        }
        // su Catalyst un clic fuori non toglie il fuoco al campo: lo fa il velo di `DesktopShell`
        .onChange(of: layout.path) { _, path in
            if path.last != .search {
                layout.showsRecents = false
                isFieldFocused = false
            }
        }
        .onChange(of: layout.showsRecents) { _, shown in
            if !shown && layout.query.isEmpty {
                isFieldFocused = false
            }
        }
    }

    /// Le ricerche recenti sotto il campo vuoto, come la tendina di Spotify.
    private var recentsDropdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Ricerche recenti")
                .font(Typography.system(16, .bold))
                .foregroundStyle(Theme.Color.textPrimary)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            ForEach(recents.prefix(8)) { item in
                DesktopRecentRow(item: item) {
                    layout.showsRecents = false
                    layout.open(item.route)
                }
            }
        }
        .padding(EdgeInsets(top: 12, leading: 8, bottom: 8, trailing: 8))
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: 0x282828)))
        .shadow(color: .black.opacity(0.3), radius: 12, y: 16)
    }

    private func arrow(_ symbol: String, help: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.system(14, .bold))
                .foregroundStyle(Theme.Color.textPrimary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(!isEnabled)
        .help(t(help))
        .accessibilityLabel(t(help))
    }

    // MARK: Il campo di ricerca

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(Typography.system(18, .medium))
                .foregroundStyle(isFieldFocused ? Theme.Color.textPrimary : Theme.Color.textSecondary)

            TextField(
                "", text: $layout.query,
                prompt: Text("Cosa vuoi ascoltare?").foregroundStyle(Theme.Color.textSecondary)
            )
            .textFieldStyle(.plain)
            .font(Typography.system(16))
            .foregroundStyle(Theme.Color.textPrimary)
            .tint(Theme.Color.accent)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .focused($isFieldFocused)
            .onSubmit { isFieldFocused = false }
            .onKeyPress(.escape) {
                isFieldFocused = false
                return .handled
            }
            .accessibilityIdentifier("search.field")

            if !layout.query.isEmpty {
                Button {
                    layout.query = ""
                    isFieldFocused = true
                } label: {
                    Image(systemName: "xmark")
                        .font(Typography.system(13, .bold))
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .buttonStyle(.hand)
                .help(t("Cancella"))
            }

            Rectangle().fill(Color.white.opacity(0.2)).frame(width: 1, height: 24)

            Button {
                layout.query = ""
                layout.showSearch()
            } label: {
                Image(systemName: layout.isSearch && layout.query.isEmpty ? "square.stack.fill" : "square.stack")
                    .font(Typography.system(18))
                    .foregroundStyle(layout.isSearch && layout.query.isEmpty ? Theme.Color.textPrimary : Theme.Color.textSecondary)
            }
            .buttonStyle(.hand)
            .help(t("Sfoglia"))
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .frame(maxWidth: 474)
        .background(Capsule().fill(Color(hex: isFieldHovered ? 0x2A2A2A : 0x1F1F1F)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(isFieldFocused ? 1 : isFieldHovered ? 0.1 : 0), lineWidth: isFieldFocused ? 2 : 1))
        .contentShape(Capsule())
        .onTapGesture { isFieldFocused = true }
        .onHover { isFieldHovered = $0 }
        .overlay(alignment: .top) {
            if layout.showsRecents, layout.query.trimmingCharacters(in: .whitespaces).isEmpty, !recents.isEmpty {
                recentsDropdown.offset(y: 54)
            }
        }
    }

    // MARK: A destra

    private var bell: some View {
        let isOn = layout.path.last == .whatsNew
        return Button { layout.open(.whatsNew) } label: {
            Image(systemName: "bell")
                .font(Typography.system(17))
                .foregroundStyle(isOn ? Theme.Color.textPrimary : Theme.Color.textSecondary)
                .frame(width: 40, height: 40)
                .overlay(alignment: .topTrailing) {
                    if news.hasNews {
                        Circle().fill(Color(hex: 0x1E5BFF)).frame(width: 8, height: 8).padding(8)
                    }
                }
        }
        .buttonStyle(PressableButtonStyle())
        .help(t("Novità"))
    }

    /// L'avatar apre la tendina dell'account sotto di sé, come nella webapp.
    private var account: some View {
        Button { isAccountOpen = true } label: {
            ProfileAvatar(name: session.username, size: 32)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color(hex: 0x1F1F1F)))
                .scaleEffect(isAccountOpen ? 1.04 : 1)
        }
        .buttonStyle(.hand)
        .help(session.username)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { accountFrame = $0 }
        .slideUpSheet(
            isPresented: $isAccountOpen,
            desktopAnchor: CGPoint(x: accountFrame.maxX - 280, y: accountFrame.maxY + 8), desktopWidth: 280
        ) { AccountMenu() }
    }
}

/// La tendina dell'account, come quella di Spotify (webapp `DesktopTop.svelte`):
/// solo testo, la freccia sulle voci che aprono yrb4g.com nel browser.
private struct AccountMenu: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var navigator: Navigator
    @ObservedObject private var privateSession = PrivateSession.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.sheetDismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(session.username)
                .font(Typography.system(12, .bold))
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .padding(EdgeInsets(top: 10, leading: 12, bottom: 8, trailing: 12))
            if !connectivity.isOffline {
                page("Statistiche di ascolto", .listeningStats)
                page("Ascoltati di recente", .recentlyPlayed)
            }
            page("Contenuti scaricati", .downloads)
            page("Impostazioni e privacy", .settings)
            if session.isRuscello {
                DesktopMenuRow(title: "Sessione privata", symbol: privateSession.isOn ? "checkmark" : nil) {
                    privateSession.set(!privateSession.isOn)
                    dismiss()
                }
                link("Password per le app", "https://yrb4g.com/account/musica")
                link("Il tuo account yG", "https://yrb4g.com/account")
            }
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1).padding(.vertical, 4)
            DesktopMenuRow(title: "Esci") {
                dismiss()
                session.signOut()
            }
        }
        .padding(4)
    }

    private func page(_ title: String, _ route: Route) -> some View {
        DesktopMenuRow(title: title) {
            dismiss()
            navigator.open(route)
        }
    }

    private func link(_ title: String, _ url: String) -> some View {
        DesktopMenuRow(title: title, symbol: "arrow.up.right") {
            dismiss()
            openURL(URL(string: url)!)
        }
    }
}

/// Una voce di una tendina del Mac: solo testo, a destra la spunta o la freccia
/// (`.item` in `DesktopTop.svelte`).
struct DesktopMenuRow: View {

    let title: String
    var symbol: String? = nil
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(t(title))
                    .font(Typography.system(14))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let symbol {
                    Image(systemName: symbol).font(Typography.system(13, .bold))
                }
            }
            .foregroundStyle(Theme.Color.textPrimary.opacity(isHovered ? 1 : 0.9))
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(isHovered ? 0.1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
        .onHover { isHovered = $0 }
    }
}

/// Il bottone tondo scuro della barra in alto (Home).
struct DesktopRoundButton: View {

    let symbol: String
    var isOn = false
    let help: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.system(19))
                .foregroundStyle(isOn || isHovered ? Theme.Color.textPrimary : Theme.Color.textSecondary)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color(hex: isHovered ? 0x2A2A2A : 0x1F1F1F)))
                .scaleEffect(isHovered ? 1.04 : 1)
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { isHovered = $0 }
        .help(t(help))
        .accessibilityLabel(t(help))
    }
}

/// Una riga della tendina delle ricerche recenti.
private struct DesktopRecentRow: View {

    let item: RecentSearchItem
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if item.kind == .artist {
                    ArtistAvatar(artistId: item.id, size: 48)
                } else {
                    Artwork(coverArt: item.coverArt, size: 48, cornerRadius: 4, placeholderSymbol: item.kind.placeholderSymbol)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title)
                        .font(Typography.system(15))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(Typography.system(13))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(isHovered ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
        .onHover { isHovered = $0 }
    }
}
