import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct HomeView: View {
    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text("Home").font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
