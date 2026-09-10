import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct MixView: View {
    let seedSongId: String
    let title: String
    let subtitle: String

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text(title).font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
