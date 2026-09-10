import CoreGraphics

/// Regola comune di apertura della ricerca nelle pagine di dettaglio:
/// si tira giù la pagina già in cima e compare la schermata di ricerca.
enum FindOnPageReveal {
    /// Quanto va tirata giù la pagina prima che la ricerca si apra.
    static let pullThreshold: CGFloat = 90
}
