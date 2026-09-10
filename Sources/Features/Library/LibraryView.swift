import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct LibraryView: View {
    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text("La tua libreria").font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
