import AVKit
import SwiftUI

/// Selettore di uscita audio di sistema (AirPlay, Bluetooth, altoparlante),
/// al posto della schermata "Connetti a un dispositivo" dell'originale.
struct AirPlayRouteButton: UIViewRepresentable {

    var tint: UIColor = UIColor(Theme.Color.textSecondary)

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = tint
        view.activeTintColor = UIColor(Theme.Color.accent)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.tintColor = tint
    }
}
