import AVKit
import SwiftUI

/// Selettore dell'uscita audio (AirPlay, Bluetooth, altoparlante).
///
/// `AVRoutePickerView` non sempre consuma il tocco: quando non lo fa, l'evento
/// scivola alla vista sottostante e finisce per attivare un altro comando —
/// nel lettore apriva la pagina dell'artista. Qui il selettore resta nascosto
/// e viene azionato da un pulsante nostro, che il tocco lo prende sempre.
struct AirPlayRouteButton: View {

    var tint: UIColor = UIColor(Theme.Color.textSecondary)
    var size: CGFloat = 17
    /// Distingue i due selettori presenti insieme, lettore e mini player.
    var identifier: String = "route"

    @StateObject private var opener = RoutePickerOpener()

    var body: some View {
        Button {
            opener.present()
        } label: {
            Image(systemName: "airplayaudio")
                .font(.system(size: size))
                .foregroundStyle(Color(tint))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .background {
            // Il selettore di sistema resta invisibile e fuori dai tocchi:
            // serve solo perché è l'unico modo di mostrare l'elenco dei
            // dispositivi con le API pubbliche.
            RoutePickerHost(opener: opener, tint: tint)
                .frame(width: 1, height: 1)
                .opacity(0.001)
                .allowsHitTesting(false)
        }
        .accessibilityLabel("Scegli dispositivo di riproduzione")
        .accessibilityIdentifier(identifier)
    }
}

/// Tiene il riferimento al selettore di sistema e sa come aprirlo.
@MainActor
final class RoutePickerOpener: ObservableObject {

    fileprivate weak var picker: AVRoutePickerView?

    func present() {
        // Il selettore espone un pulsante interno: premerlo è il modo
        // sostenuto per far comparire l'elenco dei dispositivi.
        guard let button = picker?.subviews.compactMap({ $0 as? UIButton }).first else { return }
        button.sendActions(for: .touchUpInside)
    }
}

private struct RoutePickerHost: UIViewRepresentable {

    let opener: RoutePickerOpener
    let tint: UIColor

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = tint
        view.activeTintColor = UIColor(Theme.Color.accent)
        view.prioritizesVideoDevices = false
        view.isUserInteractionEnabled = false
        Task { @MainActor in opener.picker = view }
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.tintColor = tint
    }
}
