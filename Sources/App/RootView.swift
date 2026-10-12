import SwiftUI

/// Radice dell'app: schermata di avvio, login o interfaccia principale.
struct RootView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var themes: ThemeStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Theme.Color.black.ignoresSafeArea()

            Group {
                switch session.phase {
                case .restoring:
                    LaunchView()
                        .transition(.opacity)
                case .signedOut:
                    LoginView()
                        .transition(.opacity)
                case .signedIn:
                    Group {
                        if Platform.isDesktop { DesktopShell() } else { MainTabView() }
                    }
                    .transition(.opacity)
                }
            }
            // Un tema nuovo ridisegna tutto da capo: i colori sono letti al
            // momento del disegno. Sessione e riproduzione stanno sopra e restano.
            .id(themes.revision)
        }
        .animation(.easeInOut(duration: 0.25), value: session.phase)
        .task { await session.restore() }
        // Motore audio e libreria seguono le credenziali della sessione.
        .onReceive(session.$client) { client in
            player.client = client
            library.ruscello = session.ruscello
            library.client = client
            downloads.client = client
            connectivity.client = client
            // Con il client pronto si può riprendere la sessione precedente.
            if client != nil {
                player.restoreState()
                // un download interrotto (app chiusa a metà) riprende da solo
                downloads.resumeDownloads()
            }
            Task { await session.refreshMe() }
        }
        // Connect: acceso per l'utente (impostazioni sul server), solo con Ruscello
        .onReceive(session.$me) { me in
            ConnectService.shared.configure(ruscello: session.ruscello, enabled: me?.connect ?? false, player: player)
            player.ruscello = session.ruscello
            Task { await HiddenStore.shared.load(session.ruscello) }
            Task { await NewsStore.shared.load(session.ruscello) }
        }
        // di nuovo col Wi-Fi o con la rete: i download rimasti a metà riprendono
        .onReceive(connectivity.$isExpensive.combineLatest(connectivity.$isOffline)) { _ in
            DispatchQueue.main.async { downloads.resumeDownloads() }
        }
        .onReceive(library.$likedSongIds) { _ in
            // dopo la pubblicazione: `isLiked` legge il valore nuovo
            DispatchQueue.main.async { player.refreshLikeCommand() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                ConnectService.shared.start()
                downloads.resumeDownloads()
            }
            // Uscendo si registra subito il punto raggiunto: se il sistema
            // chiude l'app in seguito, il salvataggio è già a posto.
            if phase != .active { player.saveState(force: true) }
        }
        .onAppear {
            Self.configureWindow()
            connectivity.startPolling()
            session.onSignOut = { [weak player] in
                player?.clearSavedState()
                RecentsStore.shared.clear()
                Task { await LibraryCache.shared.clear() }
            }
            player.quality = session.audioQuality
            player.cellularQuality = session.cellularQuality
            player.aheadWifi = session.aheadWifi
            player.autoplayEnabled = session.autoplay
            player.normalize = session.normalizeVolume
            player.loudness = session.loudness
            player.aheadCellular = session.aheadCellular
            downloads.quality = session.downloadQuality
            downloads.isOffline = { [weak connectivity] in connectivity?.isOffline ?? false }
            downloads.mayDownload = { [weak connectivity, weak session] in
                connectivity?.isExpensive != true || session?.downloadOverCellular == true
            }
            // Un brano già scaricato viene letto da disco invece che dalla rete.
            player.localFileResolver = { [weak downloads] songId in
                downloads?.localURL(for: songId)
            }
            player.isOffline = { [weak connectivity] in connectivity?.isOffline ?? false }
            player.isOnCellular = { [weak connectivity] in connectivity?.isExpensive ?? false }
            RecentsStore.shared.isPaused = { PrivateSession.shared.isOn }
            player.isLiked = { [weak library] in library?.isLiked($0) ?? false }
            player.toggleLike = { [weak library] in library?.toggleLike(song: $0) }
            // espliciti spenti per l'account e brani nascosti in questa sorgente: si saltano
            player.skips = { [weak session] song, context in
                (session?.me?.explicit == false && song.isExplicit)
                    || HiddenStore.shared.isHidden(in: context.id, songId: song.id)
            }
        }
        .onChange(of: session.audioQuality) { _, quality in
            player.quality = quality
        }
    }
}

extension RootView {
    /// Sul Mac la finestra è come quella di Spotify: niente barra del titolo (i
    /// tre bottoni stanno sopra la barra dell'app) e una misura minima sotto cui
    /// le tre colonne non stanno più.
    static func configureWindow() {
        #if targetEnvironment(macCatalyst)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.titlebar?.titleVisibility = .hidden
            scene.titlebar?.toolbar = nil
            scene.sizeRestrictions?.minimumSize = CGSize(width: 940, height: 600)
        }
        DesktopWindow.hookClose()
        #endif
    }
}

/// Schermata di avvio: logo centrato sul fondo più scuro del tema.
struct LaunchView: View {
    var body: some View {
        ZStack {
            Theme.Color.black.ignoresSafeArea()
            AppMark(size: 68)
        }
    }
}

/// Simbolo dell'app, lo stesso dell'icona sulla schermata home.
struct AppMark: View {

    var size: CGFloat

    var body: some View {
        Image("Logo")
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            // Stessa curvatura delle icone di sistema, così l'avvio richiama
            // il simbolo appena toccato sulla schermata home.
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
    }
}
