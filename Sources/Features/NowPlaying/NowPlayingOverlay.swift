import SwiftUI

/// Contenitore del lettore a schermo intero.
///
/// Un foglio di sistema opaco lasciava, durante il trascinamento, un fondo
/// nero sotto il lettore e — se il dito si fermava a metà — una barra nera
/// in alto alla riapertura. Qui il lettore è un livello dentro la struttura
/// principale: sale dal basso, si trascina giù seguendo il dito e sotto si
/// vede sempre la pagina vera.
struct NowPlayingOverlay: View {

    @Binding var isPresented: Bool

    /// Spostamento verticale del lettore: 0 aperto, altezza schermo chiuso.
    @State private var offset: CGFloat = 0
    @State private var isMounted = false
    /// Cresce a ogni apertura: il lettore riparte pulito (in cima, senza
    /// trascinamenti a metà) pur restando montato da chiuso.
    @State private var openCount = 0

    /// Fasce di sistema lette dalla finestra: il contenitore ignora la safe
    /// area, quindi il suo GeometryReader le riporta a zero.
    private var windowInsets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first?.windows.first { $0.isKeyWindow }?.safeAreaInsets ?? .zero
    }

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height

            ZStack {
                if isMounted {
                    // La pagina sotto si oscura appena mentre il lettore la copre.
                    Color.black
                        .opacity(0.35 * (1 - offset / height))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)

                    NowPlayingView(
                        onDismiss: close,
                        dragProgress: $offset,
                        fullHeight: height,
                        // Il contenuto parte sotto la barra di stato: senza questo
                        // i comandi in alto finivano dietro l'orologio e non si
                        // potevano toccare.
                        topInset: windowInsets.top,
                        bottomInset: windowInsets.bottom
                    )
                    .id(openCount)
                    .offset(y: offset)
                        // Angoli arrotondati mentre è staccato dal bordo, come
                        // un foglio; a riposo torna a filo.
                        .clipShape(RoundedRectangle(
                            cornerRadius: offset > 2 ? 24 : 0,
                            style: .continuous
                        ))
                        .ignoresSafeArea()
                }
            }
            .onChange(of: isPresented) { _, presented in
                if presented {
                    offset = height
                    openCount += 1
                    isMounted = true
                    withAnimation(Theme.Motion.sheet) { offset = 0 }
                } else if isMounted {
                    // Il lettore resta montato, fuori schermo: smontarlo e
                    // rimontarlo a ogni apertura costava un inciampo del
                    // thread principale proprio mentre l'utente riprendeva a
                    // scorrere la pagina sotto.
                    withAnimation(Theme.Motion.sheet) { offset = height }
                }
            }
        }
        .ignoresSafeArea()
        // Appena parte la chiusura i tocchi vanno alla pagina sotto.
        .allowsHitTesting(isPresented)
    }

    private func close() {
        isPresented = false
    }
}
