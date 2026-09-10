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

/// Simbolo dell'app: tre onde dentro un disco verde. Disegno originale.
struct AppMark: View {
    var size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Theme.Color.accent)
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                ZStack {
                    ForEach(0..<3, id: \.self) { index in
                        Arc(radiusRatio: 0.16 + CGFloat(index) * 0.10)
                            .stroke(
                                Theme.Color.black,
                                style: StrokeStyle(lineWidth: side * (0.085 - CGFloat(index) * 0.012), lineCap: .round)
                            )
                    }
                }
                .frame(width: side, height: side)
            }
            .padding(size * 0.1)
        }
        .frame(width: size, height: size)
    }

    private struct Arc: Shape {
        var radiusRatio: CGFloat

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let center = CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.10)
            path.addArc(
                center: center,
                radius: rect.width * radiusRatio,
                startAngle: .degrees(-152),
                endAngle: .degrees(-28),
                clockwise: false
            )
            return path
        }
    }
}
