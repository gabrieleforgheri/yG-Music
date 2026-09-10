import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct GenreView: View {
    let genre: String

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text(genre).font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
