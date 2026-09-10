import Foundation

/// Traduce una stringa nella lingua del dispositivo.
///
/// L'app è scritta in italiano: le stringhe del codice fanno da chiave e la
/// traduzione inglese sta in `en.lproj`. Dove il testo passa da `Text("…")`
/// SwiftUI traduce da sé; questa funzione serve dove la stringa viaggia come
/// valore, per esempio i titoli delle voci di un elenco.
func t(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Variante con valori da inserire, per i testi che contengono un numero o un nome.
func t(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), arguments: arguments)
}

/// Forma singolare o plurale a seconda della quantità.
/// L'italiano e l'inglese si comportano allo stesso modo qui: una forma per
/// l'uno e una per tutto il resto.
func tCount(_ count: Int, one: String, many: String) -> String {
    count == 1 ? t(one) : t(many, count)
}
