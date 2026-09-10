import SwiftUI

@main
struct NavifyApp: App {

    @StateObject private var session = AppSession()
    @StateObject private var player = PlayerEngine()
    @StateObject private var library = LibraryStore()
    @StateObject private var downloads = DownloadManager()

    init() {
        AppAppearance.apply()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(downloads)
                .preferredColorScheme(.dark)
                .tint(Theme.Color.accent)
        }
    }
}
