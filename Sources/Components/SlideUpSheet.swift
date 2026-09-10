import SwiftUI

/// Tendina che sale dal basso, a filo dei bordi dello schermo.
///
/// I fogli di sistema di iOS 26 lasciano un margine tutto intorno; nell'originale
/// la tendina tocca i lati e il fondo. Si usa quindi una presentazione a schermo
/// intero con lo sfondo trasparente, dentro cui la scheda viene ancorata in basso.
struct SlideUpSheet<SheetContent: View>: View {

    @Environment(\.dismiss) private var dismiss

    /// Altezza della scheda come frazione dello schermo.
    var heightRatio: CGFloat = 0.6
    @ViewBuilder var content: () -> SheetContent

    @State private var offset: CGFloat = 0
    @State private var isVisible = false

    var body: some View {
        GeometryReader { proxy in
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
                .frame(height: proxy.size.height * heightRatio, alignment: .top)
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
                .offset(y: isVisible ? offset : proxy.size.height)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            offset = max(0, value.translation.height)
                        }
                        .onEnded { value in
                            if value.translation.height > 120 || value.predictedEndTranslation.height > 220 {
                                close()
                            } else {
                                withAnimation(Theme.Motion.sheet) { offset = 0 }
                            }
                        }
                )
            }
        }
        .ignoresSafeArea()
        .presentationBackground(.clear)
        .onAppear {
            Haptics.tap()
            withAnimation(Theme.Motion.sheet) { isVisible = true }
        }
    }

    private func close() {
        withAnimation(Theme.Motion.sheet) {
            isVisible = false
            offset = 0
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
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        fullScreenCover(isPresented: isPresented) {
            SlideUpSheet(heightRatio: heightRatio, content: content)
        }
        .transaction { $0.disablesAnimations = true }
    }

    /// Variante legata a un elemento, come `sheet(item:)`.
    func slideUpSheet<Item: Identifiable, SheetContent: View>(
        item: Binding<Item?>,
        heightRatio: CGFloat = 0.6,
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        fullScreenCover(item: item) { value in
            SlideUpSheet(heightRatio: heightRatio) { content(value) }
        }
        .transaction { $0.disablesAnimations = true }
    }
}
