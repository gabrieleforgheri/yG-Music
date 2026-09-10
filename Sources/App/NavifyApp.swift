import SwiftUI

@main
struct NavifyApp: App {

    @StateObject private var session = AppSession()
    @StateObject private var player = PlayerEngine()
    @StateObject private var library = LibraryStore()
    @StateObject private var downloads = DownloadManager()
    @StateObject private var navigator = Navigator()
    @StateObject private var connectivity = Connectivity()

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
                .preferredColorScheme(.dark)
                .tint(Theme.Color.accent)
        }
    }
}
