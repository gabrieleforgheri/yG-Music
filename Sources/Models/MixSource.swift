import Foundation

/// Da cosa nasce un mix generato in locale.
/// Sostituisce le raccolte algoritmiche che il server non può fornire,
/// costruendole dalla libreria dell'utente.
enum MixSource: Hashable, Codable {
    /// Brani simili a un brano di riferimento, tramite `sonicSimilarity` di Navidrome.
    case similarTo(songId: String)
    /// Selezione casuale dentro un genere.
    case genre(String)
    /// I brani più ascoltati di un artista, allargati ai simili.
    case artist(id: String, name: String)
    /// Pescata libera dall'intera libreria.
    case discovery
    /// Un mix fatto da Ruscello (`mx-…`), letto da `/app/api/mix/:id`.
    case ruscello(id: String)
}

/// Descrizione di un mix pronto per essere mostrato in una card.
struct Mix: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let subtitle: String
    let source: MixSource
    /// Copertina rappresentativa, presa da un brano del mix.
    let coverArt: String?
    /// Tinta della fascia inferiore della card.
    let tintHex: UInt32
}
