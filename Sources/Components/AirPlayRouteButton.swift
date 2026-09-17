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
    /// Mostra accanto all'icona il nome dell'uscita in uso, quando non è
    /// l'altoparlante del telefono.
    var showsDeviceName: Bool = false

    @StateObject private var opener = RoutePickerOpener()
    @StateObject private var route = AudioRouteObserver()

    var body: some View {
        Button {
            opener.present()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: route.isExternal ? "airplayaudio.badge.exclamationmark" : "airplayaudio")
                    .font(.system(size: size))
                    .symbolVariant(.none)

                if showsDeviceName, route.isExternal, let name = route.name {
                    Text(name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            // Quando l'audio esce da un altro dispositivo il comando si accende,
            // come nell'originale.
            .foregroundStyle(route.isExternal ? Theme.Color.accent : Color(tint))
            .frame(minWidth: 44)
            .frame(height: 44)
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
        .accessibilityLabel(route.isExternal && route.name != nil
            ? t("In riproduzione su %@", route.name!)
            : t("Scegli dispositivo di riproduzione"))
        .accessibilityIdentifier(identifier)
    }
}

/// Segue l'uscita audio in uso: nome e se è un dispositivo esterno.
@MainActor
final class AudioRouteObserver: ObservableObject {

    @Published private(set) var name: String?
    @Published private(set) var isExternal = false

    private var observer: NSObjectProtocol?

    init() {
        update()
        observer = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private func update() {
        guard let output = AVAudioSession.sharedInstance().currentRoute.outputs.first else {
            name = nil
            isExternal = false
            return
        }
        name = output.portName
        // L'altoparlante e il ricevitore del telefono non sono un "dispositivo".
        isExternal = ![.builtInSpeaker, .builtInReceiver].contains(output.portType)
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
