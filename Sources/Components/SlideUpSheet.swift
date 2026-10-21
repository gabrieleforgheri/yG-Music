import SwiftUI

/// Tendina che sale dal basso, a filo dei bordi dello schermo.
///
/// I fogli di sistema di iOS 26 lasciano un margine tutto intorno; nell'originale
/// la tendina tocca i lati e il fondo. Si usa quindi una presentazione a schermo
/// intero con lo sfondo trasparente, dentro cui la scheda viene ancorata in basso.
///
/// Si trascina da qualsiasi punto, non solo dalla maniglia: il trascinamento
/// verso il basso chiude, e se la tendina ha una seconda altezza si può
/// tirare verso l'alto per allargarla.
struct SlideUpSheet<SheetContent: View>: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var navigator: Navigator

    /// Altezza iniziale della scheda come frazione dello schermo.
    var heightRatio: CGFloat = 0.6
    /// Altezza raggiungibile tirando verso l'alto; `nil` se la scheda è fissa.
    var expandedRatio: CGFloat? = nil
    /// Sul Mac: l'angolo in alto a sinistra della tendina (sotto un bottone)
    /// invece del puntatore, e quanto è larga.
    var desktopAnchor: CGPoint? = nil
    var desktopWidth: CGFloat = 320
    @ViewBuilder var content: () -> SheetContent

    /// Dito sulla scheda. È un `@GestureState`: si azzera da solo anche
    /// quando la lista dentro la scheda si prende il tocco, altrimenti la
    /// scheda restava a mezz'aria.
    @GestureState(initialValue: AxisDrag(), resetTransaction: Transaction(animation: Theme.Motion.sheet))
    private var pan: AxisDrag
    @State private var isVisible = false
    /// Sul Mac: dove stava il puntatore all'apertura, e quanto è grande il menu.
    @State private var anchor = DesktopPointer.location
    @State private var panelSize = CGSize.zero
    @State private var isExpanded = false
    /// Stato della lista dentro la scheda, dichiarato da lei.
    @State private var list = SheetContentState()
    /// Condizioni fissate al primo movimento del tocco in corso.
    @State private var touch: TouchStart?

    private struct TouchStart {
        var listWasAtTop: Bool
        var beganInList: Bool
        var beganInReservedZone: Bool
    }

    /// Spostamento della scheda, positivo verso il basso.
    private var drag: CGFloat {
        guard let touch, allows(pan.vertical, touch) else { return 0 }
        return pan.vertical
    }

    /// Dentro la lista il dito scorre la lista, salvo tirare giù da in cima,
    /// che chiude. Allargare tirando su si fa dall'intestazione.
    private func allows(_ dy: CGFloat, _ touch: TouchStart) -> Bool {
        if touch.beganInReservedZone { return false }
        if touch.beganInList {
            return dy > 0 && touch.listWasAtTop
        }
        return true
    }

    var body: some View {
        if Platform.isDesktop { desktopBody } else { phoneBody }
    }

    /// Sul Mac un menu si apre dove sta il puntatore, come il menu contestuale di
    /// Spotify desktop: alto quanto il suo contenuto (al più l'80% della
    /// finestra), spostato quel che serve per restare dentro. Un clic fuori o Esc
    /// lo chiude.
    private var desktopBody: some View {
        GeometryReader { proxy in
            let window = proxy.size
            let width = min(desktopWidth, window.width - 16)
            let anchor = desktopAnchor ?? anchor
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                    .onRightClick(top: true) { close() }

                ViewThatFits(in: .vertical) {
                    panel.fixedSize(horizontal: false, vertical: true)
                    panel.frame(height: window.height * 0.8)
                }
                .frame(width: width)
                .background(Theme.Color.sheet)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { panelSize = $0 }
                .offset(
                    x: max(8, min(anchor.x, window.width - width - 8)),
                    y: max(8, min(anchor.y, window.height - panelSize.height - 8))
                )
                .scaleEffect(isVisible ? 1 : 0.98, anchor: .topLeading)
                .opacity(isVisible && panelSize != .zero ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .presentationBackground(.clear)
        // Esc chiude: un bottone invisibile con la scorciatoia, che non sposta il fuoco
        .background(Button("", action: close).keyboardShortcut(.cancelAction).opacity(0))
        .onAppear {
            navigator.isSheetOpen = true
            withAnimation(.easeOut(duration: 0.12)) { isVisible = true }
        }
        .onDisappear { navigator.isSheetOpen = false }
    }

    private var panel: some View {
        content().environment(\.sheetDismiss, SheetDismissAction(close))
    }

    private var phoneBody: some View {
        GeometryReader { proxy in
            let screen = proxy.size.height
            let restingHeight = screen * (isExpanded ? (expandedRatio ?? heightRatio) : heightRatio)
            // Durante il trascinamento l'altezza segue il dito, con resistenza
            // oltre il limite superiore.
            let liveHeight = clampedHeight(resting: restingHeight, screen: screen)

            ZStack(alignment: .bottom) {
                Color.black
                    .opacity(isVisible ? 0.5 : 0)
                    .ignoresSafeArea()
                    .onTapGesture { close() }

                VStack(spacing: 0) {
                    Capsule()
                        .fill(Theme.Color.textPrimary.opacity(0.35))
                        .frame(width: 36, height: 4)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    content()
                        // Chi sta dentro chiude passando da qui: la scheda
                        // scende con l'animazione, poi cade la presentazione.
                        // Con `dismiss()` di sistema spariva di colpo.
                        .environment(\.sheetDismiss, SheetDismissAction(close))
                }
                .frame(maxWidth: .infinity)
                .frame(height: liveHeight, alignment: .top)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: Theme.Metric.sheetRadius,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: Theme.Metric.sheetRadius,
                        style: .continuous
                    )
                    .fill(Theme.Color.sheet)
                    .ignoresSafeArea(edges: .bottom)
                )
                .offset(y: isVisible ? max(0, drag) : screen)
                // Il gesto sta sull'intera scheda, così si trascina da ovunque.
                .simultaneousGesture(dragGesture(restingHeight: restingHeight, screen: screen))
                .onPreferenceChange(SheetContentKey.self) { list = $0 }
                // Il gesto si è azzerato (rilascio o annullamento): via le
                // condizioni del tocco.
                .onChange(of: pan) { _, pan in
                    if pan == AxisDrag() { touch = nil }
                }
            }
        }
        .ignoresSafeArea()
        .presentationBackground(.clear)
        .onAppear {
            navigator.isSheetOpen = true
            withAnimation(Theme.Motion.sheet) { isVisible = true }
        }
        .onDisappear { navigator.isSheetOpen = false }
    }

    /// Altezza mostrata durante il trascinamento verso l'alto.
    private func clampedHeight(resting: CGFloat, screen: CGFloat) -> CGFloat {
        guard drag < 0, let expandedRatio else { return resting }
        let maximum = screen * expandedRatio
        let wanted = resting - drag
        // Oltre il massimo la scheda si fa dura.
        return wanted <= maximum ? wanted : maximum + (wanted - maximum) * 0.15
    }

    private func dragGesture(restingHeight: CGFloat, screen: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .updating($pan) { value, state, transaction in
                transaction.disablesAnimations = true
                state.update(with: value)
            }
            .onChanged { value in
                if touch == nil {
                    touch = TouchStart(
                        listWasAtTop: list.isAtTop,
                        beganInList: list.frame.contains(value.startLocation),
                        beganInReservedZone: list.reservedZones.contains { $0.contains(value.startLocation) }
                    )
                }
            }
            .onEnded { value in
                guard let touch, AxisDrag.axis(of: value) == .vertical else { return }
                let travelled = value.translation.height
                let flick = value.predictedEndTranslation.height
                guard allows(travelled, touch) else { return }

                // Soglie basse: basta un gesto breve verso il basso per chiudere.
                if travelled > 40 || flick > 90 {
                    // Verso il basso: se era allargata torna all'altezza iniziale,
                    // altrimenti si chiude.
                    if isExpanded, travelled < restingHeight * 0.45 {
                        withAnimation(Theme.Motion.sheet) { isExpanded = false }
                    } else {
                        close()
                    }
                } else if expandedRatio != nil, travelled < -50 || flick < -120 {
                    withAnimation(Theme.Motion.sheet) { isExpanded = true }
                }
            }
    }

    private func close() {
        withAnimation(Platform.isDesktop ? .easeOut(duration: 0.1) : Theme.Motion.sheet) { isVisible = false }
        // Si lascia finire l'animazione prima di togliere la presentazione.
        Task {
            try? await Task.sleep(for: .milliseconds(Platform.isDesktop ? 110 : 260))
            dismiss()
        }
    }
}

extension View {
    /// Una pagina a tutto schermo (copertina grande, "Cerca in questa playlist") che
    /// riceve gli oggetti dell'app: sul Mac la presentazione non li eredita e cadeva.
    func appCover<Cover: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Cover) -> some View {
        AppObjectsReader { objects in
            fullScreenCover(isPresented: isPresented) { objects.inject(content()) }
        }
    }

    /// Presenta una tendina a filo schermo al posto del foglio di sistema.
    func slideUpSheet<SheetContent: View>(
        isPresented: Binding<Bool>,
        heightRatio: CGFloat = 0.6,
        expandedRatio: CGFloat? = nil,
        desktopAnchor: CGPoint? = nil,
        desktopWidth: CGFloat = 320,
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        AppObjectsReader { objects in
            fullScreenCover(isPresented: isPresented) {
                objects.inject(SlideUpSheet(
                    heightRatio: heightRatio, expandedRatio: expandedRatio,
                    desktopAnchor: desktopAnchor, desktopWidth: desktopWidth, content: content
                ))
            }
        }
        // Solo la presentazione va senza animazione di sistema (la scheda
        // sale da sé). `.transaction { }` senza `value:` spegneva le
        // animazioni di TUTTO il sottoalbero: era la ragione per cui le
        // spinte programmatiche nello stack di navigazione, i ritorni alla
        // radice dalla barra e altre transizioni arrivavano di colpo.
        .transaction(value: isPresented.wrappedValue) { $0.disablesAnimations = true }
    }

    /// Variante in cui è l'elemento a dire quanto deve essere alta la tendina.
    func slideUpSheet<Item: Identifiable & SheetSized, SheetContent: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        AppObjectsReader { objects in
            fullScreenCover(item: item) { value in
                objects.inject(SlideUpSheet(heightRatio: value.heightRatio, expandedRatio: value.expandedRatio) { content(value) })
            }
        }
        .transaction(value: item.wrappedValue?.id) { $0.disablesAnimations = true }
    }

    /// Variante legata a un elemento, come `sheet(item:)`.
    func slideUpSheet<Item: Identifiable, SheetContent: View>(
        item: Binding<Item?>,
        heightRatio: CGFloat = 0.6,
        expandedRatio: CGFloat? = nil,
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        AppObjectsReader { objects in
            fullScreenCover(item: item) { value in
                objects.inject(SlideUpSheet(heightRatio: heightRatio, expandedRatio: expandedRatio) { content(value) })
            }
        }
        .transaction(value: item.wrappedValue?.id) { $0.disablesAnimations = true }
    }
}

/// Quel che la lista dentro una tendina dichiara di sé: se è in cima e dove
/// sta sullo schermo. Serve alla tendina per decidere se un trascinamento è
/// suo o della lista.
struct SheetContentState: Equatable {
    var isAtTop = true
    var frame = CGRect.zero
    /// Zone della lista che hanno un gesto proprio (le maniglie di
    /// riordino): un tocco che parte lì non è mai della tendina.
    var reservedZones: [CGRect] = []
}

struct SheetContentKey: PreferenceKey {
    static var defaultValue = SheetContentState()
    static func reduce(value: inout SheetContentState, nextValue: () -> SheetContentState) {
        // I fratelli che non dichiarano nulla portano il valore predefinito:
        // non devono coprire quello della lista.
        let next = nextValue()
        if next != defaultValue { value = next }
    }
}

/// Chiusura animata della tendina, offerta al contenuto tramite l'ambiente.
/// Fuori da una tendina non fa nulla.
struct SheetDismissAction {
    var action: () -> Void = {}
    init(_ action: @escaping () -> Void = {}) { self.action = action }
    func callAsFunction() { action() }
}

private struct SheetDismissKey: EnvironmentKey {
    static let defaultValue = SheetDismissAction()
}

extension EnvironmentValues {
    var sheetDismiss: SheetDismissAction {
        get { self[SheetDismissKey.self] }
        set { self[SheetDismissKey.self] = newValue }
    }
}

/// Elemento presentato in tendina che porta con sé le proprie misure.
protocol SheetSized {
    var heightRatio: CGFloat { get }
    var expandedRatio: CGFloat? { get }
}

/// Gli oggetti dell'app che le viste leggono dall'ambiente.
///
/// Sul Mac una presentazione a schermo intero non li eredita dalla vista che la
/// apre (sul telefono sì): il menu di un brano cadeva con "No ObservableObject
/// of type LibraryStore found". Chi presenta li legge qui e li ridà al contenuto.
struct AppObjects {
    let session: AppSession
    let player: PlayerEngine
    let library: LibraryStore
    let downloads: DownloadManager
    let navigator: Navigator
    let connectivity: Connectivity
    let themes: ThemeStore

    func inject<Content: View>(_ content: Content) -> some View {
        content
            .environmentObject(session)
            .environmentObject(player)
            .environmentObject(library)
            .environmentObject(downloads)
            .environmentObject(navigator)
            .environmentObject(connectivity)
            .environmentObject(themes)
    }
}

struct AppObjectsReader<Content: View>: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var themes: ThemeStore

    @ViewBuilder var content: (AppObjects) -> Content

    var body: some View {
        content(AppObjects(
            session: session, player: player, library: library, downloads: downloads,
            navigator: navigator, connectivity: connectivity, themes: themes
        ))
    }
}
