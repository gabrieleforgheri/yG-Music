import SwiftUI

/// Ponte fra i fogli modali e gli stack di navigazione.
///
/// Un foglio ha una gerarchia propria: se ci spingi dentro una pagina, quella
/// resta confinata nel foglio. Le voci "Vai all'artista" e "Vai all'album"
/// devono invece portare alla pagina vera, a schermo intero: il foglio chiede
/// qui la destinazione, si chiude, e la struttura principale la apre.
@MainActor
final class Navigator: ObservableObject {

    /// Destinazione da aprire appena i fogli aperti si sono chiusi.
    @Published var pendingRoute: Route?
    /// Vero quando la richiesta arriva dalla riproduzione a schermo intero,
    /// che va chiusa prima di poter mostrare la pagina.
    @Published var shouldCloseNowPlaying = false

    /// Vero mentre la ricerca è a fuoco: la barra inferiore e il mini player
    /// spariscono, come nell'originale.
    @Published var isSearchFocused = false

    /// Vero mentre è aperto il pannello del profilo, che entra da sinistra.
    @Published var isSideMenuOpen = false

    /// Album, playlist o artista su cui è stata tenuta premuta la copertina.
    @Published var contextTarget: CollectionTarget?

    func open(_ route: Route, closingNowPlaying: Bool = false) {
        shouldCloseNowPlaying = closingNowPlaying
        pendingRoute = route
    }

    /// Consuma la destinazione in attesa.
    func take() -> Route? {
        defer { pendingRoute = nil }
        return pendingRoute
    }
}
