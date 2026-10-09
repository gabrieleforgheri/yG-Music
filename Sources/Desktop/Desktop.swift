import SwiftUI

/// Dove gira l'app. Sul Mac (Catalyst) l'interfaccia è quella da scrivania della
/// webapp (`ruscello/app`, `layout.desktop`): barra in alto, libreria a sinistra,
/// pannello a destra, barra dei comandi in basso.
enum Platform {
    #if targetEnvironment(macCatalyst)
    static let isDesktop = true
    #else
    static let isDesktop = false
    #endif
}

/// Stato dell'impalcatura da scrivania: pannello a destra, larghezze delle
/// colonne, pagine aperte e campo di ricerca. È `layout.svelte.ts` più il
/// router della webapp, in un oggetto solo.
@MainActor
final class DesktopLayout: ObservableObject {

    static let shared = DesktopLayout()

    enum Panel: String { case now, queue, lyrics }

    // Le misure della webapp (`layout.svelte.ts`).
    static let libIcons: CGFloat = 72
    static let libSnap: CGFloat = 160
    static let libMin: CGFloat = 240
    static let libMax: CGFloat = 600
    static let panelMin: CGFloat = 280
    static let panelMax: CGFloat = 560
    /// La colonna di mezzo non scende mai sotto questa larghezza.
    static let mainMin: CGFloat = 400

    private let defaults = UserDefaults.standard

    /// Il pannello a destra; come Spotify parte aperto su "In riproduzione".
    @Published var panel: Panel? {
        didSet { defaults.set(panel?.rawValue ?? "none", forKey: "desktop.panel") }
    }
    @Published var libWidth: CGFloat { didSet { defaults.set(Double(libWidth), forKey: "desktop.libWidth") } }
    @Published var panelWidth: CGFloat { didSet { defaults.set(Double(panelWidth), forKey: "desktop.panelWidth") } }
    /// "In riproduzione" allargato a tutta la finestra, sopra tutto tranne la barra dei comandi.
    @Published var expanded = false
    /// Il lettore grande a tutto schermo.
    @Published var fullScreen = false

    /// Il testo del campo di ricerca nella barra in alto.
    @Published var query = ""
    /// Cresce quando una scorciatoia chiede il campo di ricerca.
    @Published var focusSearch = 0
    /// Cresce quando ⌘F chiede "Cerca in questa pagina".
    @Published var findInPage = 0

    /// Le pagine aperte sopra la Home, e quelle da cui si è tornati indietro.
    @Published var path: [Route] = [] {
        didSet {
            guard !isReplaying else { return }
            if path.count < oldValue.count, path == Array(oldValue.prefix(path.count)) {
                // tornati indietro: le pagine tolte si possono riaprire con "Avanti"
                forward.append(contentsOf: oldValue.suffix(oldValue.count - path.count).reversed())
            } else if path != oldValue {
                forward = []
            }
        }
    }
    @Published private(set) var forward: [Route] = []
    private var isReplaying = false

    private init() {
        let saved = defaults.string(forKey: "desktop.panel")
        panel = saved == "none" ? nil : Panel(rawValue: saved ?? "") ?? .now
        libWidth = CGFloat(defaults.double(forKey: "desktop.libWidth")).nonZero ?? 300
        panelWidth = CGFloat(defaults.double(forKey: "desktop.panelWidth")).nonZero ?? 340
    }

    var isCompact: Bool { libWidth <= Self.libIcons }

    func toggle(_ which: Panel) { panel = panel == which ? nil : which }

    // MARK: Pagine

    var canGoBack: Bool { !path.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }
    var isHome: Bool { path.isEmpty }
    var isSearch: Bool { path.last == .search }

    func open(_ route: Route) {
        guard path.last != route else { return }
        path.append(route)
    }

    func back() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    func goForward() {
        guard let next = forward.popLast() else { return }
        isReplaying = true
        path.append(next)
        isReplaying = false
    }

    func home() { path = [] }

    /// Il campo di ricerca è cambiato: scrivendo si passa alla pagina Cerca.
    func showSearch() {
        if path.last != .search { path.append(.search) }
    }
}

private extension CGFloat {
    var nonZero: CGFloat? { self > 0 ? self : nil }
}
