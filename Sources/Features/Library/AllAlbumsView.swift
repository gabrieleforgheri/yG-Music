import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct AllAlbumsView: View {
    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text("Album").font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
