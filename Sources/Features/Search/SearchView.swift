import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct SearchView: View {
    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text("Cerca").font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
