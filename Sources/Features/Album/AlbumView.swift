import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct AlbumView: View {
    let albumId: String
    let placeholderTitle: String

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text(placeholderTitle).font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
