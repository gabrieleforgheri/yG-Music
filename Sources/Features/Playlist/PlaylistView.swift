import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct PlaylistView: View {
    let playlistId: String
    let placeholderName: String

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text(placeholderName).font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
