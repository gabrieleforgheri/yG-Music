import SwiftUI
import UniformTypeIdentifiers

/// Impostazioni: account, qualità audio, riproduzione, informazioni.
/// Ricalca la struttura a sezioni dell'originale, con le sole voci che qui hanno senso.
struct SettingsView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var themes: ThemeStore
    @ObservedObject private var privateSession = PrivateSession.shared
    @Environment(\.dismiss) private var dismiss

    @State private var isConfirmingSignOut = false
    /// Sul Mac: la X nasconde l'app invece di chiuderla (`DesktopWindow.hookClose`).
    @AppStorage("desktop.closeHides") private var closeHides = true
    @State private var isConfirmingClearDownloads = false
    @State private var serverStatus: ServerStatus = .checking
    @State private var isImportingTheme = false
    @State private var themeError: String?
    @State private var deviceName = ConnectService.shared.deviceName

    enum ServerStatus: Equatable {
        case checking
        case reachable
        case unreachable(String)
    }

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    accountHeader

                    section("Account") {
                        row(title: "Nome utente", value: session.username)
                        row(title: "Server", value: session.client?.server.baseURL.host ?? "—")
                        row(title: "Stato", value: statusText, valueColor: statusColor)
                        if session.isRuscello {
                            linkRow("Password per le app", "https://yrb4g.com/account/musica")
                            linkRow("Importa playlist da altri servizi", "https://yrb4g.com/account/musica#importa")
                            linkRow("La tua area personale su yrb4g.com", "https://yrb4g.com/account")
                        }
                    }

                    if session.isRuscello {
                        section("Dispositivi") {
                            toggle("Controlla la musica da altri dispositivi", isOn: Binding(
                                get: { session.me?.connect ?? false },
                                set: { on in Task { await session.setAccount("connect", on) } }
                            ))
                            note("Su tutti i tuoi dispositivi: vedi dove suona la musica, comandala e passala da uno all’altro.")
                            HStack {
                                Text("Nome di questo dispositivo")
                                    .font(Typography.rowTitle)
                                    .foregroundStyle(Theme.Color.textPrimary)
                                Spacer(minLength: 12)
                                TextField("", text: $deviceName)
                                    .font(Typography.rowTitle)
                                    .foregroundStyle(Theme.Color.textSecondary)
                                    .multilineTextAlignment(.trailing)
                                    .submitLabel(.done)
                                    .onSubmit { ConnectService.shared.deviceName = deviceName }
                            }
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.vertical, 12)
                        }

                        section("Canvas") {
                            toggle("Con il Wi-Fi", isOn: $session.canvasWifi)
                            toggle("Con i dati mobili", isOn: $session.canvasCellular)
                            note("Brevi video in loop al posto della copertina, quando il brano ne ha uno. Consumano qualche MB a brano.")
                        }
                    }

                    // come la webapp: una qualità col Wi-Fi e una coi dati mobili (`NWPath.isExpensive`)
                    section("Streaming con il Wi-Fi") {
                        ForEach(AudioQuality.allCases) { quality in
                            choice(quality.title, detail: t(quality.detail), isSelected: session.audioQuality == quality) {
                                session.audioQuality = quality
                                player.quality = quality
                            }
                        }
                    }

                    section("Download") {
                        ForEach(AudioQuality.allCases) { quality in
                            choice(quality.title, detail: t(quality.detail), isSelected: session.downloadQuality == quality) {
                                session.downloadQuality = quality
                                downloads.quality = quality
                            }
                        }
                    }

                    section("Streaming con i dati mobili") {
                        ForEach(AudioQuality.allCases) { quality in
                            choice(quality.title, detail: t(quality.detail), isSelected: session.cellularQuality == quality) {
                                session.cellularQuality = quality
                                player.cellularQuality = quality
                            }
                        }

                        Text("La qualità si applica al brano successivo. \"Molto alta\" trasmette il file originale senza conversione: usa più banda ma non perde nulla.")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.Color.textTertiary)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.top, 4)
                            .padding(.bottom, 8)
                    }

                    section("Riproduzione") {
                        if session.isRuscello {
                            toggle("Sessione privata", isOn: Binding(
                                get: { privateSession.isOn },
                                set: { privateSession.set($0) }
                            ))
                        }
                        if session.isRuscello {
                            toggle("Riproduzione automatica", isOn: Binding(
                                get: { session.autoplay },
                                set: { session.autoplay = $0; player.autoplayEnabled = $0 }
                            ))
                            note("Quando la coda finisce, continua con brani simili. Su questo dispositivo.")
                            toggle("Consenti contenuti espliciti", isOn: Binding(
                                get: { session.me?.explicit ?? true },
                                set: { on in Task { await session.setAccount("explicit", on) } }
                            ))
                            note("Spento, i brani con la E sono in grigio e non si ascoltano. Vale per il tuo account: su tutti i dispositivi e nelle app Subsonic.")
                        }
                        stepper("Brani in anticipo con il Wi-Fi", value: Binding(
                            get: { session.aheadWifi },
                            set: { session.aheadWifi = $0; player.aheadWifi = $0 }
                        ))
                        stepper("Brani in anticipo con i dati mobili", value: Binding(
                            get: { session.aheadCellular },
                            set: { session.aheadCellular = $0; player.aheadCellular = $0 }
                        ))
                        toggle("Normalizza il volume", isOn: Binding(
                            get: { session.normalizeVolume },
                            set: { session.normalizeVolume = $0; player.normalize = $0 }
                        ))
                        if session.normalizeVolume {
                            ForEach(Loudness.allCases) { level in
                                choice(level.title, isSelected: session.loudness == level) {
                                    session.loudness = level
                                    player.loudness = level
                                }
                            }
                        }
                        toggle("Scarica solo via Wi-Fi", isOn: Binding(
                            get: { !session.downloadOverCellular },
                            set: { session.downloadOverCellular = !$0; downloads.resumeDownloads() }
                        ))
                    }

                    if Platform.isDesktop {
                        section("Finestra") {
                            toggle("Tieni l'app aperta quando chiudi la finestra", isOn: $closeHides)
                            note("La X nasconde la finestra e la musica continua: un clic sull'icona nel Dock la riapre. Spento, la X chiude l'app.")
                        }
                    }

                    section("Aspetto") {
                        ForEach(ThemeStore.presets) { preset in
                            choice(preset.name, isSelected: ThemeStore.selection == preset.id) {
                                themes.select(preset.id)
                            }
                        }
                        if ThemeStore.selection == ThemeStore.customID {
                            choice(ThemeStore.current.name, detail: t("Importato da file"), isSelected: true) {}
                        }

                        actionRow("Importa tema…") { isImportingTheme = true }

                        ShareLink(item: ThemeFile(), preview: SharePreview(t("Tema di yG Music"))) {
                            actionLabel("Esporta tema attuale")
                        }
                        .buttonStyle(.hand)

                        Text("Un tema è un file JSON con colori, carattere, misure e disposizione. Esporta quello attuale per avere un modello da modificare. Cambiando tema l'interfaccia riparte dalla Home; la musica non si ferma.")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.Color.textTertiary)
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.top, 4)
                            .padding(.bottom, 8)
                    }

                    section("Libreria") {
                        row(title: "Brani preferiti", value: "\(library.likedSongs.count)")
                        row(title: "Album salvati", value: "\(library.savedAlbums.count)")
                        row(title: "Artisti seguiti", value: "\(library.followedArtists.count)")
                        row(title: "Playlist", value: "\(library.playlists.count)")
                        if session.isRuscello {
                            NavigationLink(value: Route.hiddenSongs) { actionLabel("Brani nascosti") }
                                .buttonStyle(.hand)
                        }

                        Button {
                            Task { await library.refresh() }
                        } label: {
                            Text("Ricarica la libreria")
                                .font(Typography.rowTitle)
                                .foregroundStyle(Theme.Color.accent)
                                .padding(.horizontal, Theme.Metric.screenPadding)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.hand)
                    }

                    section("Spazio") {
                        row(title: "Brani scaricati", value: "\(downloads.downloadedSongIds.count)")
                        row(title: "Spazio occupato", value: downloads.usedSpaceText)

                        Button(role: .destructive) {
                            isConfirmingClearDownloads = true
                        } label: {
                            Text("Rimuovi tutti i download")
                                .font(Typography.rowTitle)
                                .foregroundStyle(Theme.Color.error)
                                .padding(.horizontal, Theme.Metric.screenPadding)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.hand)
                        .disabled(downloads.downloadedSongIds.isEmpty)
                    }

                    section("Informazioni") {
                        row(title: "Versione", value: appVersion)
                        row(title: "Protocollo", value: "Subsonic 1.16.1")
                        Link(destination: URL(string: "https://github.com/fredric27/navify")!) {
                            row(title: "Powered by Navify", value: "GitHub")
                        }
                    }

                    Button(role: .destructive) {
                        isConfirmingSignOut = true
                    } label: {
                        Text("Disconnetti")
                            .font(Typography.button)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Capsule().strokeBorder(Theme.Color.textPrimary.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.97))
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.top, 32)
                }
                .padding(.bottom, MainTabView.bottomContentInset)
            }
        }
        .navigationTitle(t("Impostazioni"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Color.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task { await checkServer() }
        .fileImporter(isPresented: $isImportingTheme, allowedContentTypes: [.json]) { result in
            do {
                try themes.importTheme(from: result.get())
            } catch {
                themeError = ThemeError.message(for: error)
            }
        }
        .appAlert(
            "Tema non valido",
            isPresented: Binding(get: { themeError != nil }, set: { if !$0 { themeError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(themeError ?? "")
        }
        .appAlert("Rimuovere tutti i download?", isPresented: $isConfirmingClearDownloads) {
            Button("Annulla", role: .cancel) {}
            Button("Rimuovi", role: .destructive) { downloads.removeAll() }
        } message: {
            Text("I brani resteranno ascoltabili in streaming.")
        }
        .appAlert("Vuoi disconnetterti?", isPresented: $isConfirmingSignOut) {
            Button("Annulla", role: .cancel) {}
            Button("Disconnetti", role: .destructive) { session.signOut() }
        } message: {
            Text("Le credenziali verranno rimosse dal portachiavi di questo dispositivo.")
        }
    }

    // MARK: Pezzi

    private var accountHeader: some View {
        HStack(spacing: 14) {
            ProfileAvatar(name: session.username, size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.username)
                    .font(Typography.system(20, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                Text(session.client?.server.baseURL.host ?? "")
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 20)
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t(title))
                .font(Typography.system(13, .bold))
                .foregroundStyle(Theme.Color.textSecondary)
                .padding(.horizontal, Theme.Metric.screenPadding)
                .padding(.top, 20)
                .padding(.bottom, 6)
            content()
        }
    }

    private func row(title: String, value: String, valueColor: Color = Theme.Color.textSecondary) -> some View {
        HStack {
            Text(t(title))
                .font(Typography.rowTitle)
                .foregroundStyle(Theme.Color.textPrimary)
            Spacer(minLength: 12)
            Text(t(value))
                .font(Typography.subtitle)
                .foregroundStyle(valueColor)
                .lineLimit(1)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 12)
    }

    /// Voce di una scelta singola, con il segno di spunta su quella attiva.
    private func choice(_ title: String, detail: String? = nil, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t(title))
                        .font(Typography.rowTitle)
                        .foregroundStyle(Theme.Color.textPrimary)
                    if let detail {
                        Text(detail)
                            .font(Typography.subtitle)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(Typography.system(15, .semibold))
                        .foregroundStyle(Theme.Color.accent)
                }
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
    }

    private func actionRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { actionLabel(title) }
            .buttonStyle(.hand)
    }

    /// Didascalia sotto un'impostazione.
    private func note(_ text: String) -> some View {
        Text(t(text))
            .font(Typography.caption)
            .foregroundStyle(Theme.Color.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.bottom, 8)
    }

    /// Voce che apre una pagina di yrb4g.com nel browser.
    private func linkRow(_ title: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack {
                Text(t(title))
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                Spacer(minLength: 12)
                Image(systemName: "arrow.up.right")
                    .font(Typography.system(13, .semibold))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
    }

    private func actionLabel(_ title: String) -> some View {
        Text(t(title))
            .font(Typography.rowTitle)
            .foregroundStyle(Theme.Color.accent)
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }

    /// Da 0 a 3, come "Brani in anticipo" della webapp.
    private func stepper(_ title: String, value: Binding<Int>) -> some View {
        Stepper(value: value, in: 0...3) {
            HStack {
                Text(t(title))
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                Spacer(minLength: 12)
                Text("\(value.wrappedValue)")
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 8)
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(t(title))
                .font(Typography.rowTitle)
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .tint(Theme.Color.accent)
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 8)
    }

    private var statusText: String {
        switch serverStatus {
        case .checking: return "Verifica in corso…"
        case .reachable: return "Connesso"
        case .unreachable: return "Non raggiungibile"
        }
    }

    private var statusColor: Color {
        switch serverStatus {
        case .checking: return Theme.Color.textSecondary
        case .reachable: return Theme.Color.accent
        case .unreachable: return Theme.Color.error
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private func checkServer() async {
        guard let client = session.client else {
            serverStatus = .unreachable("Nessun server configurato")
            return
        }
        do {
            try await client.ping()
            serverStatus = .reachable
        } catch {
            serverStatus = .unreachable(error.localizedDescription)
        }
    }
}
