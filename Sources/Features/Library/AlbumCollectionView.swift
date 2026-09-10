import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct AlbumCollectionView: View {
    let title: String
    let listType: String
    let genre: String?

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text(title).font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
