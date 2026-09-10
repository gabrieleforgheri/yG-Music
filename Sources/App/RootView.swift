import SwiftUI

/// Radice dell'app: schermata di avvio, login o interfaccia principale.
struct RootView: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var connectivity: Connectivity

    var body: some View {
        ZStack {
            Theme.Color.black.ignoresSafeArea()

            switch session.phase {
            case .restoring:
                LaunchView()
                    .transition(.opacity)
            case .signedOut:
                LoginView()
                    .transition(.opacity)
            case .signedIn:
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.phase)
        .task { await session.restore() }
        // Motore audio e libreria seguono le credenziali della sessione.
        .onReceive(session.$client) { client in
            player.client = client
            library.client = client
            downloads.client = client
            connectivity.client = client
        }
        .onAppear {
            connectivity.startPolling()
            player.quality = session.audioQuality
            downloads.quality = session.audioQuality
            // Un brano già scaricato viene letto da disco invece che dalla rete.
            player.localFileResolver = { [weak downloads] songId in
                downloads?.localURL(for: songId)
            }
        }
        .onChange(of: session.audioQuality) { _, quality in
            player.quality = quality
            downloads.quality = quality
        }
    }
}

/// Schermata di avvio: logo centrato su fondo nero, come all'apertura di Spotify.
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
