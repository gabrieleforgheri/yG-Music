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
    @EnvironmentObject private var downloads: DownloadManager

    @State private var selectedTab: AppTab = .home
    @State private var isNowPlayingPresented = false
    @State private var isCreatePresented = false
    @State private var savedInTarget: Song?
    /// Ogni tab ha il proprio stack, così la profondità di navigazione si conserva cambiando scheda.
    @State private var homePath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var libraryPath = NavigationPath()

    /// Spazio da lasciare in fondo ai contenuti scorrevoli perché non finiscano
    /// sotto mini player e barra inferiore.
    static var bottomContentInset: CGFloat {
        // sul Mac la barra dei comandi sta fuori dalla pagina
        if Platform.isDesktop { return 24 }
        return Theme.Metric.miniPlayerHeight + Theme.Metric.tabBarHeight + 16
    }

    var body: some View {
        SideMenuContainer {
            mainContent
        }
        // La tastiera non deve comprimere nulla: copre e basta. Messo qui,
        // sulla radice, e non sui singoli figli che non avevano effetto.
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private var mainContent: some View {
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
            // e sotto è piena, così le icone restano leggibili su qualsiasi copertina.
            // La barra sospesa ha un fondo suo e lascia vedere il contenuto.
            if Theme.layout.tabBar == .classic {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    // Sopra è trasparente, sotto il mini player diventa piena e chiude
                    // sullo stesso colore del fondo pagina.
                    LinearGradient(
                        stops: [
                            .init(color: Theme.Color.base.opacity(0), location: 0),
                            .init(color: Theme.Color.base.opacity(0.92), location: 0.32),
                            .init(color: Theme.Color.base, location: 0.5),
                            .init(color: Theme.Color.base, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: player.hasActiveTrack ? 210 : 130)
                }
                .ignoresSafeArea(edges: .bottom)
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .allowsHitTesting(false)
            }

            // La velatura della scheda Crea sta sotto la barra inferiore, che
            // resta leggibile e utilizzabile come nell'originale.
            CreatePanel(isOpen: $isCreatePresented)

            VStack(spacing: 0) {
                if player.hasActiveTrack, !isCreatePresented {
                    MiniPlayerBar(
                        onTap: { isNowPlayingPresented = true },
                        onSavedTapped: { savedInTarget = $0 }
                    )
                        .padding(.horizontal, Theme.layout.tabBar == .floating ? 16 : Theme.Metric.miniPlayerInset)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                NavifyTabBar(
                    selected: $selectedTab,
                    isCreateOpen: isCreatePresented,
                    onReselect: popToRoot,
                    onAction: {
                        withAnimation(Theme.Motion.sheet) { isCreatePresented.toggle() }
                    }
                )
                .background(
                    Theme.Color.base
                        .opacity(isCreatePresented ? 1 : 0)
                        .ignoresSafeArea(edges: .bottom)
                )

                if connectivity.isOffline {
                    Text("Non sei in linea")
                        .font(Typography.system(12, .medium))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)
                        .padding(.bottom, 2)
                        .transition(.opacity)
                }
            }
            .animation(Theme.Motion.control, value: connectivity.isOffline)
            .animation(Theme.Motion.sheet, value: player.hasActiveTrack)
            // La tastiera copre la barra e il mini player senza sollevarli:
            // una tastiera che spinge in alto la navigazione non esiste nell'originale.
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .slideUpSheet(item: $savedInTarget, heightRatio: 0.62) { SavedInSheet(song: $0) }
        .slideUpSheet(item: $navigator.contextTarget, heightRatio: 0.62) {
            CollectionActionSheet(target: $0)
        }
        .overlay {
            NowPlayingOverlay(isPresented: $isNowPlayingPresented)
        }
        // Gli avvisi stanno sopra a tutto, lettore compreso, appena sopra il mini player.
        .overlay(alignment: .bottom) {
            ToastView()
                .padding(.bottom, Theme.Metric.miniPlayerHeight + Theme.Metric.tabBarHeight + 14)
        }
        .onChange(of: navigator.pendingRoute) { _, route in
            guard route != nil else { return }
            let closesPlayer = navigator.shouldCloseNowPlaying
            if closesPlayer { isNowPlayingPresented = false }
            // L'attesa serve solo quando c'è una tendina o il lettore da
            // chiudere prima: altrimenti la pagina si spinge subito, con la
            // transizione di sistema, senza mostrare nulla nel mezzo.
            Task {
                if closesPlayer || navigator.hasOpenSheet {
                    try? await Task.sleep(for: .milliseconds(closesPlayer ? 340 : 280))
                }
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
            switch DebugAutoLogin.initialOverlay {
            case "menu": navigator.isSideMenuOpen = true
            case "create": isCreatePresented = true
            default: break
            }
            if let route = DebugAutoLogin.initialRoute {
                switch selectedTab {
                case .home: homePath.append(route)
                case .search: searchPath.append(route)
                case .library: libraryPath.append(route)
                case .create: break
                }
            }
            if let albumId = DebugAutoLogin.albumToDownload {
                Task {
                    guard let client = session.client,
                          let album = try? await client.album(id: albumId),
                          !album.tracks.isEmpty
                    else { return }
                    downloads.download(
                        DownloadedCollection(
                            id: album.id,
                            kind: .album,
                            title: album.name,
                            subtitle: album.artist ?? "",
                            coverArt: album.coverArt,
                            songIds: album.tracks.map(\.id)
                        ),
                        songs: album.tracks
                    )
                }
            }
            if let autoplay = DebugAutoLogin.autoplayAlbum {
                Task {
                    var tracks: [Song] = []
                    var title = ""
                    if let album = try? await session.client?.album(id: autoplay.id), !album.tracks.isEmpty {
                        tracks = album.tracks
                        title = album.name
                    } else {
                        tracks = downloads.songs(inCollection: autoplay.id)
                        title = downloads.collections.first { $0.id == autoplay.id }?.title ?? ""
                    }
                    guard !tracks.isEmpty else { return }
                    player.play(
                        songs: tracks,
                        startAt: 0,
                        context: PlaybackContext(kind: .album, title: title, id: autoplay.id)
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
        // Azzerare il percorso salta alla radice senza transizione. Togliere
        // l'ultima pagina lascia al sistema la sua animazione di ritorno;
        // per una pila più profonda si toglie il resto subito dopo.
        switch tab {
        case .home: popAnimated(&homePath)
        case .search: popAnimated(&searchPath)
        case .library, .create: popAnimated(&libraryPath)
        }
    }

    private func popAnimated(_ path: inout NavigationPath) {
        guard !path.isEmpty else { return }
        // Cambiare il percorso da qui non produce nessuna transizione: la pagina
        // sparisce di colpo. Il ritorno lo fa il controller di navigazione, con
        // la stessa animazione del pulsante indietro; SwiftUI aggiorna poi il
        // percorso da sé, come per il gesto dal bordo.
        if let navigation = UINavigationController.frontmost, navigation.viewControllers.count > 1 {
            navigation.popToRootViewController(animated: true)
        } else {
            path.removeLast(path.count)
        }
    }
}

extension UINavigationController {
    /// Il controller di navigazione della scheda visibile.
    static var frontmost: UINavigationController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) else { return nil }
        return deepest(in: window)
    }

    private static func deepest(in view: UIView) -> UINavigationController? {
        var found: UINavigationController?
        for subview in view.subviews {
            if let controller = subview.next as? UINavigationController, controller.view === subview {
                found = controller
            }
            if let inner = deepest(in: subview) { found = inner }
        }
        return found
    }
}

/// Barra inferiore disegnata a mano: sfondo sfumato verso il nero, tre voci, etichette sotto le icone.
struct NavifyTabBar: View {

    @Binding var selected: AppTab
    /// Vero mentre la scheda Crea è aperta: il "+" diventa una X bianca.
    var isCreateOpen: Bool = false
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
                        if tab.isAction, isCreateOpen {
                            ZStack {
                                Circle().fill(Theme.Color.textPrimary)
                                Image(systemName: "xmark")
                                    .font(Typography.system(18, .semibold))
                                    .foregroundStyle(Theme.Color.base)
                            }
                            .frame(width: 46, height: 46)
                            .frame(height: 24)
                        } else {
                            Image(systemName: tab == selected ? tab.iconFilled : tab.iconOutline)
                                .font(Typography.system(22, tab == selected && !tab.isAction ? .semibold : .regular))
                                .frame(height: 24)
                            if Theme.layout.tabLabels {
                                Text(t(tab.title))
                                    .font(Typography.tabLabel)
                                    .lineLimit(1)
                            }
                        }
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
        .modifier(FloatingTabBar(isOn: Theme.layout.tabBar == .floating))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabbar")
    }
}

/// Variante sospesa della barra inferiore: una capsula staccata dai bordi.
private struct FloatingTabBar: ViewModifier {
    var isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content
                .padding(.bottom, 6)
                .background(
                    Capsule()
                        .fill(Theme.Color.surfaceHighlight)
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
        } else {
            content
        }
    }
}
