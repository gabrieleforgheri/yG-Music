import SwiftUI

/// Le tre destinazioni della barra inferiore.
enum AppTab: Int, CaseIterable, Identifiable {
    case home, search, library

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .search: return "Cerca"
        case .library: return "La tua libreria"
        }
    }

    var iconFilled: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "books.vertical.fill"
        }
    }

    var iconOutline: String {
        switch self {
        case .home: return "house"
        case .search: return "magnifyingglass"
        case .library: return "books.vertical"
        }
    }
}

/// Struttura principale: contenuto a tutta pagina, mini player e barra inferiore sovrapposte.
struct MainTabView: View {

    @EnvironmentObject private var player: PlayerEngine

    @State private var selectedTab: AppTab = .home
    @State private var isNowPlayingPresented = false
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
                case .library:
                    NavigationStack(path: $libraryPath) {
                        LibraryView().withAppDestinations()
                    }
                }
            }

            VStack(spacing: 0) {
                if player.hasActiveTrack {
                    MiniPlayerBar(onTap: { isNowPlayingPresented = true })
                        .padding(.horizontal, Theme.Metric.miniPlayerInset)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                NavifyTabBar(selected: $selectedTab, onReselect: popToRoot)
            }
            .animation(Theme.Motion.sheet, value: player.hasActiveTrack)
        }
        .fullScreenCover(isPresented: $isNowPlayingPresented) {
            NowPlayingView()
        }
    }

    /// Ritoccare la scheda già attiva riporta in cima allo stack, come nell'originale.
    private func popToRoot(_ tab: AppTab) {
        switch tab {
        case .home: homePath = NavigationPath()
        case .search: searchPath = NavigationPath()
        case .library: libraryPath = NavigationPath()
        }
    }
}

/// Barra inferiore disegnata a mano: sfondo sfumato verso il nero, tre voci, etichette sotto le icone.
struct NavifyTabBar: View {

    @Binding var selected: AppTab
    var onReselect: (AppTab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    if tab == selected {
                        onReselect(tab)
                    } else {
                        selected = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab == selected ? tab.iconFilled : tab.iconOutline)
                            .font(.system(size: 22, weight: tab == selected ? .semibold : .regular))
                            .frame(height: 24)
                        Text(tab.title)
                            .font(Typography.tabLabel)
                            .lineLimit(1)
                    }
                    .foregroundStyle(tab == selected ? Theme.Color.textPrimary : Theme.Color.textSecondary)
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
        .background(
            LinearGradient(
                colors: [Theme.Color.base.opacity(0), Theme.Color.black.opacity(0.92), Theme.Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }
}
