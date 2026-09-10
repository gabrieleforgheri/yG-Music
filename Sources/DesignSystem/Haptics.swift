import UIKit

/// Ritorno tattile, con la stessa grana che usa il sistema.
///
/// I generatori vengono tenuti in vita e preparati in anticipo: crearli al
/// momento del tocco introduce un ritardo percepibile.
@MainActor
enum Haptics {

    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()

    /// Tocco leggero: interruttori, chip, comandi secondari.
    static func tap() {
        light.impactOccurred()
        light.prepare()
    }

    /// Tocco pieno: aggiunta ai preferiti, avvio di una raccolta.
    static func impact() {
        medium.impactOccurred()
        medium.prepare()
    }

    /// Scatto secco: presa e rilascio di una riga che si sta riordinando.
    static func snap() {
        rigid.impactOccurred()
        rigid.prepare()
    }

    /// Passaggio da una posizione all'altra durante un trascinamento.
    static func change() {
        selection.selectionChanged()
        selection.prepare()
    }

    /// Segno di spunta: due colpi ravvicinati, il secondo più pieno.
    /// È il "tu-tup" del tratto tirato su un foglio.
    static func check() {
        light.impactOccurred(intensity: 0.7)
        light.prepare()
        Task {
            try? await Task.sleep(for: .milliseconds(55))
            medium.impactOccurred(intensity: 1.0)
            medium.prepare()
        }
    }

    /// Operazione andata a buon fine.
    static func success() {
        notification.notificationOccurred(.success)
        notification.prepare()
    }

    static func warning() {
        notification.notificationOccurred(.warning)
        notification.prepare()
    }

    /// Chiamata all'avvio: i generatori pronti rispondono senza ritardo.
    static func prepareAll() {
        light.prepare()
        medium.prepare()
        rigid.prepare()
        selection.prepare()
        notification.prepare()
    }
}
