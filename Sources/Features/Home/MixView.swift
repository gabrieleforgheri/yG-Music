import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct MixView: View {
    let mix: Mix

    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text(mix.title).font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
