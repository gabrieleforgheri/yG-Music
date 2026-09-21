import UIKit

/// Aspetto globale di UIKit, che SwiftUI eredita per navigazione e liste.
enum AppAppearance {

    /// AsyncImage passa da `URLSession.shared`: senza una cache capiente le
    /// copertine già viste vengono riscaricate a ogni comparsa.
    static func configureImageCache() {
        URLCache.shared = URLCache(
            memoryCapacity: 64 << 20,
            diskCapacity: 512 << 20,
            diskPath: "navify-images"
        )
    }

    static func apply() {
        let navigation = UINavigationBarAppearance()
        navigation.configureWithTransparentBackground()
        navigation.backgroundColor = .clear
        navigation.shadowColor = .clear
        navigation.titleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont(name: "Figtree-Bold", size: 16) ?? .systemFont(ofSize: 16, weight: .bold)
        ]
        UINavigationBar.appearance().standardAppearance = navigation
        UINavigationBar.appearance().scrollEdgeAppearance = navigation
        UINavigationBar.appearance().compactAppearance = navigation
        UINavigationBar.appearance().tintColor = .white

        UITableView.appearance().backgroundColor = .clear
        UICollectionView.appearance().backgroundColor = .clear

        // La tab bar è disegnata a mano: quella di sistema resta nascosta.
        UITabBar.appearance().isHidden = true

        UIScrollView.appearance().keyboardDismissMode = .interactive
    }
}

/// Ripristina il ritorno indietro con lo scorrimento dal bordo sinistro.
///
/// Le pagine di dettaglio nascondono la barra di navigazione per disegnarne una
/// propria, e in quel caso il sistema disattiva il gesto. Impostare il delegato
/// solo in `viewDidLoad` non bastava: SwiftUI ricrea e riconfigura il
/// controller in momenti diversi, e in molte pagine il gesto restava spento.
/// Qui il delegato viene rimesso a ogni comparsa e a ogni cambio di gerarchia.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {

    open override func viewDidLoad() {
        super.viewDidLoad()
        restoreBackSwipe()
    }

    open override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        restoreBackSwipe()
    }

    open override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        restoreBackSwipe()
    }

    private func restoreBackSwipe() {
        guard let recognizer = interactivePopGestureRecognizer else { return }
        recognizer.delegate = self
        recognizer.isEnabled = true
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard viewControllers.count > 1 else { return false }
        // Quando il sistema chiede se partire la traslazione è spesso ancora
        // zero: giudicare da quella lo bloccava. Si usa la velocità, che è
        // già nota, e si accetta qualunque movimento che vada a destra.
        if let pan = gestureRecognizer as? UIPanGestureRecognizer {
            let velocity = pan.velocity(in: pan.view)
            return velocity.x > 0 && velocity.x > abs(velocity.y) * 0.8
        }
        return true
    }

    /// Il gesto non deve rubare gli scorrimenti orizzontali interni alla pagina,
    /// come quelli delle liste di card.
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        false
    }

    /// Il ritorno vince sugli altri riconoscitori della pagina.
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        false
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf other: UIGestureRecognizer
    ) -> Bool {
        // Gli scorrimenti orizzontali interni devono fallire prima che il ritorno parta.
        false
    }
}
