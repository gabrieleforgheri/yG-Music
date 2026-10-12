import SwiftUI

@main
struct YGMusicApp: App {

    #if targetEnvironment(macCatalyst)
    @UIApplicationDelegateAdaptor(DesktopKeys.self) private var desktopKeys
    #endif
    @StateObject private var session = AppSession()
    @StateObject private var player = PlayerEngine()
    @StateObject private var library = LibraryStore()
    @StateObject private var downloads = DownloadManager()
    @StateObject private var navigator = Navigator()
    @StateObject private var connectivity = Connectivity()
    @StateObject private var themes = ThemeStore.shared

    init() {
        AppAppearance.configureImageCache()
        AppAppearance.apply()
        Haptics.prepareAll()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(downloads)
                .environmentObject(navigator)
                .environmentObject(connectivity)
                .environmentObject(themes)
                .preferredColorScheme(Theme.scheme)
                .tint(Theme.Color.accent)
        }
        #if targetEnvironment(macCatalyst)
        .commands { DesktopCommands(session: session, player: player, library: library) }
        #endif
    }
}
