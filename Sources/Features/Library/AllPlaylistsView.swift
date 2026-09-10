import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct AllPlaylistsView: View {

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text("Playlist").font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
