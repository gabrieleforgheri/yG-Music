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
    @ObservedObject private var privateSession = PrivateSession.shared
    @Environment(\.openURL) private var openURL

    @FocusState private var isFieldFocused: Bool
    @State private var isFieldHovered = false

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
            if !text.isEmpty { layout.showSearch() }
        }
        .onChange(of: layout.focusSearch) { _, _ in isFieldFocused = true }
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
                .buttonStyle(.plain)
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
            .buttonStyle(.plain)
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

    /// La tendina dell'account, come quella di Spotify: solo testo.
    private var account: some View {
        Menu {
            Section(session.username) {
                if !connectivity.isOffline {
                    Button(t("Statistiche di ascolto")) { layout.open(.listeningStats) }
                    Button(t("Ascoltati di recente")) { layout.open(.recentlyPlayed) }
                }
                Button(t("Contenuti scaricati")) { layout.open(.downloads) }
                Button(t("Impostazioni e privacy")) { layout.open(.settings) }
            }
            if session.isRuscello {
                Toggle(t("Sessione privata"), isOn: Binding(
                    get: { privateSession.isOn },
                    set: { privateSession.set($0) }
                ))
                Button(t("Password per le app")) { openURL(URL(string: "https://yrb4g.com/account/musica")!) }
                Button(t("Il tuo account yG")) { openURL(URL(string: "https://yrb4g.com/account")!) }
            }
            Divider()
            Button(t("Esci")) { session.signOut() }
        } label: {
            ProfileAvatar(name: session.username, size: 32)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color(hex: 0x1F1F1F)))
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .help(session.username)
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
