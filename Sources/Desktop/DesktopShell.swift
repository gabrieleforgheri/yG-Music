import SwiftUI

/// L'impalcatura sul Mac, come Spotify desktop (webapp `App.svelte`, ramo
/// `desktop`): pannelli arrotondati su fondo nero. In alto la barra con Home e
/// Cerca, a sinistra la libreria, al centro le pagine, a destra il pannello
/// (In riproduzione, Coda o Testo), sotto la barra dei comandi a tutta larghezza.
struct DesktopShell: View {

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var layout = DesktopLayout.shared
    @ObservedObject private var selection = DesktopSelection.shared

    @State private var savedInTarget: Song?
    @State private var isDevicesPresented = false
    /// Larghezza della colonna all'inizio di un trascinamento della maniglia.
    @State private var dragStart: CGFloat?
    @State private var pendingNavTask: Task<Void, Never>?

    /// Il pannello "In riproduzione" c'è solo se qualcosa suona.
    private var panel: DesktopLayout.Panel? {
        layout.panel == .now && !player.hasActiveTrack ? nil : layout.panel
    }

    var body: some View {
        Group {
            if layout.mini { DesktopMiniPlayer() } else { shell }
        }
        .slideUpSheet(item: $layout.songMenu, heightRatio: 0.62) { SongActionSheet(song: $0) }
    }

    private var shell: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            // Sotto i 960 pt con pannello destro aperto la libreria si compatta a icone,
            // garantendo che la colonna di mezzo non scenda mai sotto mainMin (400 pt)
            let compact = layout.isCompact || (width < 960 && panel != nil)
            // 16 = i margini della pagina, 16 = i due spazi fra le colonne
            let room = width - 32 - DesktopLayout.mainMin
            let maxPanelRoom = max(DesktopLayout.panelMin, room - (compact ? DesktopLayout.libIcons : DesktopLayout.libMin))
            let panelWidth = panel == nil ? 0 : clamp(
                layout.panelWidth, DesktopLayout.panelMin,
                min(DesktopLayout.panelMax, maxPanelRoom)
            )
            let libMax = max(DesktopLayout.libMin, min(DesktopLayout.libMax, room - panelWidth))
            let libWidth = compact ? DesktopLayout.libIcons : clamp(layout.libWidth, DesktopLayout.libMin, libMax)

            VStack(spacing: 0) {
                DesktopTopBar()
                    .frame(height: 64)
                    // la tendina delle ricerche recenti scende sopra le pagine
                    .zIndex(1)

                HStack(spacing: 0) {
                    LibraryView()
                        .frame(width: libWidth)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    DesktopResizer(
                        onStart: { dragStart = libWidth },
                        onMove: { dx in
                            let wanted = (dragStart ?? libWidth) + dx
                            layout.libWidth = wanted < DesktopLayout.libSnap
                                ? DesktopLayout.libIcons
                                : clamp(wanted, DesktopLayout.libMin, libMax)
                        },
                        // il doppio clic allarga quanto serve al nome più lungo, come nella webapp
                        onFit: { layout.libWidth = clamp(fittingLibraryWidth, DesktopLayout.libMin, libMax) }
                    )

                    main
                        .environment(\.desktopMainWidth, width - 16 - libWidth - 8 - (panel == nil ? 0 : panelWidth + 8))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    if let panel {
                        DesktopResizer(
                            onStart: { dragStart = panelWidth },
                            onMove: { dx in
                                layout.panelWidth = clamp(
                                    (dragStart ?? panelWidth) - dx, DesktopLayout.panelMin,
                                    min(DesktopLayout.panelMax, room - libWidth)
                                )
                            },
                            onFit: { layout.panelWidth = DesktopLayout.panelMin }
                        )

                        DesktopPanel(panel: panel)
                            .frame(width: panelWidth)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
                // un clic fuori dal campo di ricerca chiude la tendina delle recenti
                .overlay {
                    if layout.showsRecents {
                        Color.black.opacity(0.001).onTapGesture { layout.showsRecents = false }
                    }
                }

                // come Spotify desktop: la striscia verde quando la musica suona su un altro dispositivo
                if let remote = player.remote {
                    Button { isDevicesPresented = true } label: {
                        Label(t("In riproduzione su %@", remote.name), systemImage: "speaker.wave.2.fill")
                            .font(Typography.system(13, .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.horizontal, 24)
                            .frame(height: 24)
                            .background(Theme.Color.accentBright)
                    }
                    .buttonStyle(.hand)
                }

                DesktopPlayerBar(
                    onDevices: { isDevicesPresented = true },
                    onSavedTapped: { savedInTarget = $0 }
                )
                .frame(height: 72)
            }
        }
        .background(Color.black.ignoresSafeArea())
        // la barra in alto sta alla pari dei tre bottoni della finestra, come in Spotify
        .ignoresSafeArea(edges: .top)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .slideUpSheet(item: $savedInTarget, heightRatio: 0.62) { SavedInSheet(song: $0) }
        .slideUpSheet(item: $navigator.contextTarget, heightRatio: 0.62) { CollectionActionSheet(target: $0) }
        .slideUpSheet(isPresented: $isDevicesPresented, heightRatio: 0.6) { DeviceSheet() }
        .slideUpSheet(item: $selection.menu, heightRatio: 0.45) { SelectionActionSheet(batch: $0) }
        .overlay {
            if layout.expanded, player.hasActiveTrack {
                // sopra tutto tranne la barra dei comandi (e la striscia del dispositivo)
                DesktopExpandedNow()
                    .padding(.bottom, 72 + (player.remote == nil ? 0 : 24))
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.easeOut(duration: 0.25), value: layout.expanded)
        .overlay {
            if layout.showsShortcuts { DesktopShortcutsSheet { layout.showsShortcuts = false } }
        }
        .overlay(alignment: .bottom) {
            ToastView().padding(.bottom, 72 + 16)
        }
        #if DEBUG
        // Aggancio di sviluppo: apre direttamente una pagina (YGMUSIC_ROUTE) o un pannello (YGMUSIC_PANEL).
        .onAppear {
            if let route = DebugAutoLogin.initialRoute { layout.path = [route] }
            if DebugAutoLogin.initialTab == .search { layout.path = [.search] }
            if let panel = ProcessInfo.processInfo.environment["YGMUSIC_PANEL"] {
                layout.panel = DesktopLayout.Panel(rawValue: panel)
            }
            if let query = ProcessInfo.processInfo.environment["YGMUSIC_QUERY"] { layout.query = query }
        }
        #endif
        .onChange(of: navigator.pendingRoute) { _, route in
            guard route != nil else { return }
            let closesPlayer = navigator.shouldCloseNowPlaying
            layout.closeExpanded()
            pendingNavTask?.cancel()
            pendingNavTask = Task {
                // la tendina (o il lettore grande) si chiude prima che la pagina cambi sotto
                if closesPlayer || navigator.hasOpenSheet {
                    try? await Task.sleep(for: .milliseconds(closesPlayer ? 340 : 280))
                }
                guard !Task.isCancelled else { return }
                if let destination = navigator.take() { layout.open(destination) }
            }
        }
    }

    private var main: some View {
        ZStack(alignment: .bottom) {
            Theme.Color.base

            NavigationStack(path: $layout.path) {
                HomeView().withAppDestinations()
            }

            if connectivity.isOffline {
                Text("Non sei in linea")
                    .font(Typography.system(12, .medium))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Theme.Color.surfaceHighlight))
                    .padding(.bottom, 12)
            }
        }
    }

    /// La larghezza a cui nessun titolo della libreria viene troncato: copertina, margini e testo.
    private var fittingLibraryWidth: CGFloat {
        let names = library.playlists.map(\.name) + library.savedAlbums.map(\.name) + library.followedArtists.map(\.name)
        let font = UIFont(name: "PlusJakartaSans-Regular", size: 15) ?? .systemFont(ofSize: 15)
        let longest = names.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return ceil(longest) + 48 + 12 + 16 + 16 + 8
    }

    private func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(max(value, low), max(low, high))
    }
}

/// La maniglia sul bordo di una colonna, nello spazio di 8 punti fra i pannelli
/// (webapp `Resizer.svelte`): si trascina per allargare, doppio clic per adattare.
struct DesktopResizer: View {

    var onStart: () -> Void
    var onMove: (CGFloat) -> Void
    var onFit: () -> Void

    @State private var isHovered = false
    @State private var isDragging = false

    var body: some View {
        Color.clear
            .frame(width: 8)
            .frame(maxHeight: .infinity)
            .overlay {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(isDragging ? 0.6 : 0.3))
                    .frame(width: 2)
                    .padding(.vertical, 8)
                    .opacity(isHovered || isDragging ? 1 : 0)
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .desktopCursor(.resize)
            .onTapGesture(count: 2, perform: onFit)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            onStart()
                        }
                        onMove(drag.translation.width)
                    }
                    .onEnded { _ in isDragging = false }
            )
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .accessibilityLabel("Ridimensiona")
    }
}
