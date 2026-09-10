import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct AllArtistsView: View {
    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text("Artisti").font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
