import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct LikedSongsView: View {
    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text("Brani che ti piacciono").font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
