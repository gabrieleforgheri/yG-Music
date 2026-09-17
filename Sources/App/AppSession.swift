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

    /// Impostazioni utente persistite fuori dal portachiavi.
    @AppStorage("audioQuality") var audioQuality: AudioQuality = .lossless
    @AppStorage("downloadOverCellular") var downloadOverCellular: Bool = false
    @AppStorage("gaplessPlayback") var gaplessPlayback: Bool = true
    @AppStorage("normalizeVolume") var normalizeVolume: Bool = true
    @AppStorage("canvasEnabled") var canvasEnabled: Bool = true

    /// Ripristina la sessione salvata all'avvio; verifica che il server risponda ancora.
    func restore() async {
        #if DEBUG
        // In sviluppo le credenziali possono arrivare dall'ambiente di lancio.
        if let injected = DebugAutoLogin.credentials {
            let candidate = SubsonicClient(credentials: injected)
            client = candidate
            navidrome = NavidromeClient(credentials: injected)
            username = injected.username
            phase = .signedIn
            return
        }
        #endif

        guard let credentials = CredentialStore.load() else {
            phase = .signedOut
            return
        }
        let candidate = SubsonicClient(credentials: credentials)
        do {
            try await candidate.ping()
            client = candidate
            navidrome = NavidromeClient(credentials: credentials)
            username = credentials.username
            phase = .signedIn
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
        let credentials = Credentials(baseURL: baseURL, username: username, password: password)
        let candidate = SubsonicClient(credentials: credentials)
        try await candidate.ping()

        CredentialStore.save(credentials)
        client = candidate
        navidrome = NavidromeClient(credentials: credentials)
        self.username = username
        phase = .signedIn
    }

    /// Chiamata prima di chiudere la sessione, per ripulire quel che resta.
    var onSignOut: (() -> Void)?

    func signOut() {
        onSignOut?()
        CredentialStore.clear()
        client = nil
        navidrome = nil
        username = ""
        phase = .signedOut
    }
}
