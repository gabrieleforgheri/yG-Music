import SwiftUI

// Segnaposto temporaneo: sostituito dall'implementazione definitiva.
struct SettingsView: View {
    var body: some View {
        ZStack {
            Theme.Color.base.ignoresSafeArea()
            Text("Impostazioni").font(Typography.title).foregroundStyle(Theme.Color.textPrimary)
        }
    }
}
