import SwiftUI
import Combine

/// Stato di autenticazione dell'app. Radice di tutta la navigazione.
@MainActor
final class AppSession: ObservableObject {

    enum Phase: Equatable {
        /// Verifica iniziale delle credenziali salvate, mentre è visibile la schermata di avvio.
        case restoring
        case signedOut
        case signedIn
    }

    @Published private(set) var phase: Phase = .restoring
    @Published private(set) var client: SubsonicClient?
    /// Per le poche operazioni fuori dal protocollo Subsonic, come la
    /// copertina di una playlist.
    @Published private(set) var navidrome: NavidromeClient?
    @Published private(set) var username: String = ""
    /// Il server è Ruscello: si accendono le funzioni di yG Music.
    @Published private(set) var isRuscello = false
    /// Utente e opzioni di Ruscello (`/app/api/io`), quando il server è Ruscello.
    @Published private(set) var me: RuscelloClient.Me?

    /// Foto profilo dell'utente (SSO Authentik su Ruscello), se disponibile.
    var avatarURL: URL? {
        guard let avatar = me?.avatar?.trimmingCharacters(in: .whitespaces), !avatar.isEmpty else { return nil }
        if let direct = URL(string: avatar), direct.scheme != nil {
            return direct
        }
        if let base = client?.server.baseURL {
            let relative = avatar.hasPrefix("/") ? String(avatar.dropFirst()) : avatar
            return base.appendingPathComponent(relative)
        }
        return nil
    }

    /// L'API di yG Music, solo con Ruscello.
    var ruscello: RuscelloClient? {
        guard isRuscello, let client else { return nil }
        return RuscelloClient(subsonic: client)
    }

    /// Ricarica `me`; senza rete tiene quello di prima.
    /// Un'impostazione dell'account su Ruscello (`explicit`, `connect`): vale su ogni dispositivo.
    func setAccount(_ key: String, _ on: Bool) async {
        do {
            try await ruscello?.send("PUT", "impostazioni", json: [key: on])
            await refreshMe()
        } catch {
            toast(t("Non è stato possibile salvare"))
        }
    }

    func refreshMe() async {
        guard let ruscello else { me = nil; return }
        if let fresh = try? await ruscello.me() { me = fresh }
    }

    /// Impostazioni utente persistite fuori dal portachiavi.
    @AppStorage("audioQuality") var audioQuality: AudioQuality = .lossless
    /// Coi dati mobili; `audioQuality` vale col Wi-Fi.
    @AppStorage("cellularQuality") var cellularQuality: AudioQuality = .normal
    @AppStorage("downloadQuality") var downloadQuality: AudioQuality = .high
    @AppStorage("autoplay") var autoplay: Bool = true
    @AppStorage("aheadWifi") var aheadWifi: Int = 1
    @AppStorage("aheadCellular") var aheadCellular: Int = 1
    @AppStorage("downloadOverCellular") var downloadOverCellular: Bool = false
    @AppStorage("normalizeVolume") var normalizeVolume: Bool = true
    @AppStorage("loudness") var loudness: Loudness = .normal
    @AppStorage("canvasWifi") var canvasWifi: Bool = true
    @AppStorage("canvasCellular") var canvasCellular: Bool = true

    /// Ripristina la sessione salvata all'avvio; verifica che il server risponda ancora.
    func restore() async {
        #if DEBUG
        // In sviluppo le credenziali possono arrivare dall'ambiente di lancio.
        if let injected = DebugAutoLogin.credentials {
            let candidate = SubsonicClient(credentials: injected)
            isRuscello = (try? await candidate.ping()) == "ruscello"
            client = candidate
            navidrome = NavidromeClient(credentials: injected)
            username = injected.username
            phase = .signedIn
            Task { await refreshMe() }
            return
        }
        #endif

        guard var credentials = CredentialStore.load() else {
            phase = .signedOut
            return
        }
        isRuscello = credentials.isRuscello
        let candidate = SubsonicClient(credentials: credentials)
        do {
            let type = try await candidate.ping()
            if type != credentials.serverType {
                credentials.serverType = type
                CredentialStore.save(credentials)
                isRuscello = credentials.isRuscello
            }
            client = candidate
            navidrome = NavidromeClient(credentials: credentials)
            username = credentials.username
            phase = .signedIn
            Task { await refreshMe() }
        } catch let error as SubsonicError where error.requiresReauthentication {
            // Password cambiata o utente rimosso: si torna al login.
            CredentialStore.clear()
            phase = .signedOut
        } catch {
            // Server irraggiungibile: si entra comunque, le schermate mostreranno l'errore
            // e riproveranno da sole. Meglio che sbattere fuori l'utente per un problema di rete.
            client = candidate
            navidrome = NavidromeClient(credentials: credentials)
            username = credentials.username
            phase = .signedIn
        }
    }

    /// Verifica le credenziali contro il server e, se valide, apre la sessione.
    func signIn(server: String, username: String, password: String) async throws {
        guard let baseURL = Credentials.normalize(server: server) else {
            throw SubsonicError.invalidServer
        }
        try await signIn(Credentials(baseURL: baseURL, username: username, password: password))
    }

    /// Apre la sessione con credenziali già pronte (anche quelle del login yrb4g.com).
    func signIn(_ given: Credentials) async throws {
        var credentials = given
        let candidate = SubsonicClient(credentials: credentials)
        credentials.serverType = try await candidate.ping()

        CredentialStore.save(credentials)
        isRuscello = credentials.isRuscello
        client = candidate
        navidrome = NavidromeClient(credentials: credentials)
        self.username = credentials.username
        phase = .signedIn
        Task { await refreshMe() }
    }

    /// Chiamata prima di chiudere la sessione, per ripulire quel che resta.
    var onSignOut: (() -> Void)?

    func signOut() {
        onSignOut?()
        CredentialStore.clear()
        client = nil
        navidrome = nil
        username = ""
        isRuscello = false
        me = nil
        phase = .signedOut
    }
}
