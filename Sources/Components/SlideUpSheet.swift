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
    @ViewBuilder var content: () -> SheetContent

    /// Spostamento durante il trascinamento, positivo verso il basso.
    @State private var drag: CGFloat = 0
    @State private var isVisible = false
    @State private var isExpanded = false

    var body: some View {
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
                        .fill(Color.white.opacity(0.35))
                        .frame(width: 36, height: 4)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    content()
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
            .onChanged { value in
                // Solo i movimenti prevalentemente verticali.
                guard abs(value.translation.height) > abs(value.translation.width) * 0.8 else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    drag = value.translation.height
                }
            }
            .onEnded { value in
                let travelled = value.translation.height
                let flick = value.predictedEndTranslation.height

                if travelled > 60 || flick > 140 {
                    // Verso il basso: se era allargata torna all'altezza iniziale,
                    // altrimenti si chiude.
                    if isExpanded, travelled < restingHeight * 0.45 {
                        withAnimation(Theme.Motion.sheet) {
                            isExpanded = false
                            drag = 0
                        }
                    } else {
                        close()
                    }
                } else if expandedRatio != nil, travelled < -50 || flick < -120 {
                    withAnimation(Theme.Motion.sheet) {
                        isExpanded = true
                        drag = 0
                    }
                } else {
                    withAnimation(Theme.Motion.sheet) { drag = 0 }
                }
            }
    }

    private func close() {
        withAnimation(Theme.Motion.sheet) {
            isVisible = false
            drag = 0
        }
        // Si lascia finire l'animazione prima di togliere la presentazione.
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            dismiss()
        }
    }
}

extension View {
    /// Presenta una tendina a filo schermo al posto del foglio di sistema.
    func slideUpSheet<SheetContent: View>(
        isPresented: Binding<Bool>,
        heightRatio: CGFloat = 0.6,
        expandedRatio: CGFloat? = nil,
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        fullScreenCover(isPresented: isPresented) {
            SlideUpSheet(heightRatio: heightRatio, expandedRatio: expandedRatio, content: content)
        }
        .transaction { $0.disablesAnimations = true }
    }

    /// Variante legata a un elemento, come `sheet(item:)`.
    func slideUpSheet<Item: Identifiable, SheetContent: View>(
        item: Binding<Item?>,
        heightRatio: CGFloat = 0.6,
        expandedRatio: CGFloat? = nil,
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        fullScreenCover(item: item) { value in
            SlideUpSheet(heightRatio: heightRatio, expandedRatio: expandedRatio) { content(value) }
        }
        .transaction { $0.disablesAnimations = true }
    }
}
