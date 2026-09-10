import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct NowPlayingView: View {
    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text("In riproduzione").font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
