import SwiftUI

/// Le tre destinazioni della barra inferiore.
enum AppTab: Int, CaseIterable, Identifiable {
    case home, search, library, create

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .search: return "Cerca"
        case .library: return "La tua libreria"
        case .create: return "Crea"
        }
    }

    var iconFilled: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "books.vertical.fill"
        case .create: return "plus"
        }
    }

    var iconOutline: String {
        switch self {
        case .home: return "house"
        case .search: return "magnifyingglass"
        case .library: return "books.vertical"
        case .create: return "plus"
        }
    }

    /// "Crea" non è una schermata: apre un foglio e lascia la scheda dov'era.
    var isAction: Bool { self == .create }
}

/// Struttura principale: contenuto a tutta pagina, mini player e barra inferiore sovrapposte.
struct MainTabView: View {

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var connectivity: Connectivity

    @State private var selectedTab: AppTab = .home
    @State private var isNowPlayingPresented = false
    @State private var isCreatePresented = false
    /// Ogni tab ha il proprio stack, così la profondità di navigazione si conserva cambiando scheda.
    @State private var homePath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var libraryPath = NavigationPath()

    /// Spazio da lasciare in fondo ai contenuti scorrevoli perché non finiscano
    /// sotto mini player e barra inferiore.
    static var bottomContentInset: CGFloat {
        Theme.Metric.miniPlayerHeight + Theme.Metric.tabBarHeight + 16
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.Color.base.ignoresSafeArea()

            Group {
                switch selectedTab {
                case .home:
                    NavigationStack(path: $homePath) {
                        HomeView().withAppDestinations()
                    }
                case .search:
                    NavigationStack(path: $searchPath) {
                        SearchView().withAppDestinations()
                    }
                case .library, .create:
                    NavigationStack(path: $libraryPath) {
                        LibraryView().withAppDestinations()
                    }
                }
            }

            // La sfumatura è un livello a sé, ancorato in basso: sopra è trasparente
            // e sotto è nera piena, così le icone restano leggibili su qualsiasi copertina.
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                LinearGradient(
                    colors: [
                        Theme.Color.black.opacity(0),
                        Theme.Color.black.opacity(0.7),
                        Theme.Color.black
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: player.hasActiveTrack ? 230 : 150)
            }
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                if player.hasActiveTrack {
                    MiniPlayerBar(onTap: { isNowPlayingPresented = true })
                        .padding(.horizontal, Theme.Metric.miniPlayerInset)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                NavifyTabBar(
                    selected: $selectedTab,
                    onReselect: popToRoot,
                    onAction: { isCreatePresented = true }
                )

                if connectivity.isOffline {
                    Text("Non sei in linea")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                        .padding(.bottom, 2)
                        .transition(.opacity)
                }
            }
            .animation(Theme.Motion.control, value: connectivity.isOffline)
            .animation(Theme.Motion.sheet, value: player.hasActiveTrack)
        }
        .fullScreenCover(isPresented: $isNowPlayingPresented) {
            NowPlayingView()
        }
        .sheet(isPresented: $isCreatePresented) {
            CreateSheet()
        }
        .onChange(of: navigator.pendingRoute) { _, route in
            guard route != nil else { return }
            if navigator.shouldCloseNowPlaying { isNowPlayingPresented = false }
            // Un istante di attesa: i fogli devono chiudersi prima che la pagina
            // venga spinta, altrimenti la transizione salta.
            Task {
                try? await Task.sleep(for: .milliseconds(320))
                guard let destination = navigator.take() else { return }
                switch selectedTab {
                case .home: homePath.append(destination)
                case .search: searchPath.append(destination)
                case .library: libraryPath.append(destination)
                case .create: break
                }
            }
        }
        #if DEBUG
        .onAppear {
            // Aggancio di sviluppo: apre direttamente una scheda o una pagina.
            if let tab = DebugAutoLogin.initialTab { selectedTab = tab }
            if let route = DebugAutoLogin.initialRoute {
                switch selectedTab {
                case .home: homePath.append(route)
                case .search: searchPath.append(route)
                case .library: libraryPath.append(route)
                case .create: break
                }
            }
            if let autoplay = DebugAutoLogin.autoplayAlbum {
                Task {
                    guard let client = session.client,
                          let album = try? await client.album(id: autoplay.id),
                          !album.tracks.isEmpty
                    else { return }
                    player.play(
                        songs: album.tracks,
                        startAt: 0,
                        context: PlaybackContext(kind: .album, title: album.name, id: album.id)
                    )
                    if autoplay.openFullScreen {
                        try? await Task.sleep(for: .seconds(1))
                        isNowPlayingPresented = true
                    }
                }
            }
        }
        #endif
    }

    /// Ritoccare la scheda già attiva riporta in cima allo stack, come nell'originale.
    private func popToRoot(_ tab: AppTab) {
        switch tab {
        case .home: homePath = NavigationPath()
        case .search: searchPath = NavigationPath()
        case .library, .create: libraryPath = NavigationPath()
        }
    }
}

/// Barra inferiore disegnata a mano: sfondo sfumato verso il nero, tre voci, etichette sotto le icone.
struct NavifyTabBar: View {

    @Binding var selected: AppTab
    var onReselect: (AppTab) -> Void
    var onAction: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    if tab.isAction {
                        onAction()
                    } else if tab == selected {
                        onReselect(tab)
                    } else {
                        selected = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab == selected ? tab.iconFilled : tab.iconOutline)
                            .font(.system(size: 22, weight: tab == selected && !tab.isAction ? .semibold : .regular))
                            .frame(height: 24)
                        Text(tab.title)
                            .font(Typography.tabLabel)
                            .lineLimit(1)
                    }
                    .foregroundStyle(tab == selected && !tab.isAction ? Theme.Color.textPrimary : Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(tab == selected ? [.isSelected] : [])
            }
        }
        .frame(height: Theme.Metric.tabBarHeight)
        .padding(.top, 6)
    }
}
