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
/// propria, e in quel caso il sistema disattiva il gesto. Facendo da delegato
/// del riconoscitore lo si riabilita ovunque ci sia una pagina da cui tornare.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {

    open override func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard viewControllers.count > 1 else { return false }
        // Il riconoscitore di sistema chiede uno spostamento netto prima di
        // partire: qui basta un movimento verso destra, così il ritorno
        // risponde subito invece di richiedere una trascinata lunga.
        if let pan = gestureRecognizer as? UIPanGestureRecognizer {
            return pan.translation(in: pan.view).x > 0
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
}
