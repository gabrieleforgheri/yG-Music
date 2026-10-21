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

    /// Una cartella di sistema dell'app. Sul Mac l'app non è in una sandbox e
    /// quelle cartelle sono di tutte le app: ci va una sottocartella col suo nome,
    /// o cache e download finiscono sciolti in `~/Library`.
    static func folder(_ which: FileManager.SearchPathDirectory) -> URL {
        let base = FileManager.default.urls(for: which, in: .userDomainMask)[0]
        guard isDesktop else { return base }
        let own = base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.gabrieleforghieri.ygmusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        return own
    }

    /// Il nome con cui il dispositivo si presenta (Connect, password per le app).
    /// Sul Mac `UIDevice` dice solo "Mac": si prende il nome di rete del computer.
    static var deviceName: String {
        guard isDesktop else { return UIDevice.current.name }
        var buffer = [CChar](repeating: 0, count: 256)
        guard gethostname(&buffer, buffer.count) == 0 else { return "Mac" }
        let host = String(cString: buffer).components(separatedBy: ".")[0].replacingOccurrences(of: "-", with: " ")
        return host.isEmpty ? "Mac" : host
    }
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
    /// Il foglio ⌘/ delle scorciatoie.
    @Published var showsShortcuts = false
    /// La tendina delle ricerche recenti sotto il campo in alto.
    @Published var showsRecents = false
    /// La finestra ridotta a mini player.
    @Published var mini = false
    /// Il brano di cui il tasto destro ha chiesto il menu (`songContextMenu`).
    @Published var songMenu: Song?

    /// Il testo del campo di ricerca nella barra in alto.
    @Published var query = ""
    /// Cresce quando una scorciatoia chiede il campo di ricerca.
    @Published var focusSearch = 0
    /// Cresce quando ⌘F chiede "Cerca in questa pagina".
    @Published var findInPage = 0
    /// Il filtro della libreria chiesto da una scorciatoia (`LibraryView.LibraryFilter`).
    @Published var libraryFilter = ""
    /// Il volume da ritrovare togliendo il silenzioso.
    var volumeBeforeMute: Float?

    func toggleMute(_ player: PlayerEngine) {
        if player.volume > 0 {
            volumeBeforeMute = player.volume
            player.volume = 0
        } else {
            let restore = volumeBeforeMute ?? 0.5
            player.volume = restore > 0 ? restore : 0.5
            volumeBeforeMute = nil
        }
    }

    /// Le pagine aperte sopra la Home, e quelle da cui si è tornati indietro.
    @Published var path: [Route] = [] {
        didSet {
            // le righe scelte erano di un'altra pagina
            if path != oldValue { DesktopSelection.shared.clear() }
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

    /// Chiude la vista allargata e, se serve, esce dallo schermo intero.
    func closeExpanded() {
        if DesktopWindow.isFullScreen { DesktopWindow.toggleFullScreen() }
        expanded = false
    }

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

/// La finestra del Mac. Catalyst non ha un comando per lo schermo intero: lo si
/// chiede alla finestra di AppKit che sta sotto.
enum DesktopWindow {

    private static var window: NSObject? {
        #if targetEnvironment(macCatalyst)
        let app = (NSClassFromString("NSApplication") as? NSObject.Type)?.value(forKey: "sharedApplication") as? NSObject
        return (app?.value(forKey: "keyWindow") ?? app?.value(forKey: "mainWindow")) as? NSObject
        #else
        return nil
        #endif
    }

    static var isFullScreen: Bool {
        // NSWindow.StyleMask.fullScreen
        ((window?.value(forKey: "styleMask") as? UInt) ?? 0) & (1 << 14) != 0
    }

    static func toggleFullScreen() {
        _ = window?.perform(Selector(("toggleFullScreen:")), with: nil)
    }

    /// Sempre in primo piano (NSWindow.Level.floating), per il mini player.
    static func setFloating(_ on: Bool) {
        window?.setValue(on ? 3 : 0, forKey: "level")
    }

    private static var app: NSObject? {
        (NSClassFromString("NSApplication") as? NSObject.Type)?.value(forKey: "sharedApplication") as? NSObject
    }

    /// La X della finestra (e ⌘W), come in Spotify: nasconde l'app (la musica
    /// continua, il Dock la riapre) invece di chiuderla. Si spegne dalle
    /// impostazioni (`desktop.closeHides`). Catalyst non lascia dire di no alla
    /// chiusura: si risponde al posto del delegato AppKit della finestra.
    static func hookClose() {
        #if targetEnvironment(macCatalyst)
        let selector = Selector(("windowShouldClose:"))
        guard !isCloseHooked, let owner = NSClassFromString("UINSSceneWindowController"),
              let method = class_getInstanceMethod(owner, selector) else { return }
        isCloseHooked = true
        typealias ShouldClose = @convention(c) (AnyObject, Selector, AnyObject) -> Bool
        let original = unsafeBitCast(method_getImplementation(method), to: ShouldClose.self)
        let block: @convention(block) (AnyObject, AnyObject) -> Bool = { delegate, window in
            let isTerminating = (app?.value(forKey: "isTerminating") as? Bool) ?? false
            if isTerminating { return original(delegate, selector, window) }
            guard UserDefaults.standard.object(forKey: "desktop.closeHides") as? Bool ?? true else {
                return original(delegate, selector, window)
            }
            _ = app?.perform(Selector(("hide:")), with: nil)
            return false
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        #endif
    }

    private static var isCloseHooked = false
}

/// Il puntatore del Mac, come nella webapp: manina su ciò che si clicca, frecce
/// sulle maniglie, mano che afferra sui trascinamenti. Catalyst non ha
/// `pointerStyle`: si chiede a `NSCursor` di AppKit.
enum DesktopCursor: String {
    case hand = "pointingHandCursor"
    case resize = "resizeLeftRightCursor"
    case grab = "openHandCursor"
    case grabbing = "closedHandCursor"

    /// Le viste sotto il puntatore che vogliono un cursore: vale l'ultima entrata,
    /// così uscire da un bottone dentro una riga non rimette la freccia.
    private static var stack: [(id: UUID, cursor: DesktopCursor)] = []

    static func enter(_ id: UUID, _ cursor: DesktopCursor) {
        stack.removeAll { $0.id == id }
        stack.append((id, cursor))
        apply()
    }

    static func leave(_ id: UUID) {
        guard stack.contains(where: { $0.id == id }) else { return }
        stack.removeAll { $0.id == id }
        apply()
    }

    static func apply() {
        let name = stack.last?.cursor.rawValue ?? "arrowCursor"
        let cursor = (NSClassFromString("NSCursor") as? NSObject.Type)?.value(forKey: name) as? NSObject
        _ = cursor?.perform(Selector(("set")))
    }
}

private struct DesktopCursorModifier: ViewModifier {

    let cursor: DesktopCursor
    @State private var id = UUID()
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                if inside, isEnabled { DesktopCursor.enter(id, cursor) } else { DesktopCursor.leave(id) }
            }
            .onChange(of: cursor) { _, cursor in DesktopCursor.swap(id, cursor) }
            // una vista tolta mentre il puntatore è sopra non riceve l'uscita
            .onDisappear { DesktopCursor.leave(id) }
    }
}

extension DesktopCursor {
    /// Cambia il cursore di una vista già sotto il puntatore (afferra → afferrato).
    static func swap(_ id: UUID, _ cursor: DesktopCursor) {
        if stack.contains(where: { $0.id == id }) { enter(id, cursor) }
    }
}

extension View {
    /// Il cursore del Mac sopra questa vista. Sul telefono non fa niente.
    @ViewBuilder
    func desktopCursor(_ cursor: DesktopCursor) -> some View {
        if Platform.isDesktop { modifier(DesktopCursorModifier(cursor: cursor)) } else { self }
    }
}

/// Come `.plain`, con la manina sul Mac.
struct HandButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(.plain).desktopCursor(.hand)
    }
}

extension PrimitiveButtonStyle where Self == HandButtonStyle {
    static var hand: HandButtonStyle { HandButtonStyle() }
}

private extension CGFloat {
    var nonZero: CGFloat? { self > 0 ? self : nil }
}

/// La larghezza della colonna di mezzo: sotto i 620 punti le righe dei brani
/// perdono la colonna dell'album (nella webapp è una `@container` query).
private struct DesktopMainWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1000
}

extension EnvironmentValues {
    var desktopMainWidth: CGFloat {
        get { self[DesktopMainWidthKey.self] }
        set { self[DesktopMainWidthKey.self] = newValue }
    }
}

// MARK: - Tasto destro

extension View {
    /// Il clic col tasto destro (o con due dita sul trackpad). Sul telefono non fa niente.
    /// `top`: la vista sta sopra le pagine (la vista allargata) e vince su quel che copre.
    @ViewBuilder
    func onRightClick(top: Bool = false, _ action: @escaping () -> Void) -> some View {
        if Platform.isDesktop { background(RightClickCatcher(isTop: top, action: action)) } else { self }
    }

    /// Una modifica che vale solo sul telefono (i menu di sistema, che sul Mac sono quelli dell'app).
    @ViewBuilder
    func phoneOnly<Changed: View>(_ change: (Self) -> Changed) -> some View {
        if Platform.isDesktop { self } else { change(self) }
    }

    /// Tasto destro su un brano fuori dalle righe delle liste: il suo menu, che apre `DesktopShell`.
    func songContextMenu(_ song: Song?, top: Bool = false) -> some View {
        onRightClick(top: top) { if let song { DesktopLayout.shared.songMenu = song } }
    }
}

/// Dove sta il puntatore nella finestra: i menu si aprono lì.
enum DesktopPointer {
    static var location = CGPoint.zero
    /// I tasti tenuti premuti all'ultimo movimento del puntatore.
    static var modifiers: UIKeyModifierFlags = []
}

/// Il clic destro arriva dall'interazione di sistema per i menu contestuali,
/// messa una volta sola sulla vista radice: i riconoscitori di tocco col tasto
/// secondario su Catalyst non scattavano mai. L'interazione non mostra un menu
/// suo: cerca la vista sotto il puntatore fra quelle registrate e la avvisa.
private final class RightClickHub: NSObject, UIContextMenuInteractionDelegate {

    static let shared = RightClickHub()
    private let catchers = NSHashTable<RightClickCatcher.Catcher>.weakObjects()
    private weak var root: UIView?

    func add(_ catcher: RightClickCatcher.Catcher, in window: UIWindow) {
        catchers.add(catcher)
        guard let view = window.rootViewController?.view, view !== root else { return }
        root = view
        view.addInteraction(UIContextMenuInteraction(delegate: self))
        view.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:))))
    }

    @objc private func hovered(_ hover: UIHoverGestureRecognizer) {
        DesktopPointer.location = hover.location(in: nil)
        DesktopPointer.modifiers = hover.modifierFlags
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let view = interaction.view else { return nil }
        DesktopPointer.location = view.convert(location, to: nil)

        var topVC = view.window?.rootViewController
        while let presented = topVC?.presentedViewController, !presented.isBeingDismissed {
            topVC = presented
        }

        let candidates: [RightClickCatcher.Catcher]
        if let topView = topVC?.view, topVC !== view.window?.rootViewController {
            candidates = catchers.allObjects.filter { $0.isDescendant(of: topView) }
        } else {
            candidates = catchers.allObjects
        }

        // la più piccola sotto il puntatore: una riga dentro una sezione vince sulla sezione
        var hits = candidates
            .filter { $0.window != nil && $0.bounds.contains(view.convert(location, to: $0)) }
        if hits.contains(where: \.isTop) { hits.removeAll { !$0.isTop } }
        let hit = hits
            .min { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
        hit?.action()
        return nil
    }
}

private struct RightClickCatcher: UIViewRepresentable {

    var isTop = false
    let action: () -> Void

    func makeUIView(context: Context) -> Catcher {
        let view = Catcher()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: Catcher, context: Context) {
        view.action = action
        view.isTop = isTop
    }

    final class Catcher: UIView {
        var action: () -> Void = {}
        var isTop = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { RightClickHub.shared.add(self, in: window) }
        }
    }
}
