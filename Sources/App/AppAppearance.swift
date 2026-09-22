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
            .font: UIFont(name: "PlusJakartaSans-Bold", size: 16) ?? .systemFont(ofSize: 16, weight: .bold)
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

/// Ritorno indietro con lo scorrimento dal bordo sinistro, indipendente dalla
/// barra di navigazione.
///
/// Le pagine di dettaglio nascondono la barra di sistema per disegnarne una
/// propria, e SwiftUI in quel caso toglie di mezzo il riconoscitore di ritorno:
/// riabilitarlo o fargli da delegato non basta, perché non c'è. Qui il
/// controller di navigazione riceve un riconoscitore di bordo proprio, che
/// pilota la stessa transizione interattiva del sistema: il dito trascina la
/// pagina, e al rilascio si completa o si annulla secondo la strada fatta.
extension UINavigationController {

    open override func viewDidLoad() {
        super.viewDidLoad()
        installEdgeBackSwipe()
    }


    private static var installedKey = 0

    private func installEdgeBackSwipe() {
        guard objc_getAssociatedObject(self, &Self.installedKey) == nil else { return }
        objc_setAssociatedObject(self, &Self.installedKey, true, .OBJC_ASSOCIATION_RETAIN)

        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeBackSwipe(_:)))
        edge.edges = .left
        edge.delegate = self
        view.addGestureRecognizer(edge)
        // Il riconoscitore di sistema, quando c'è, non deve litigare con questo.
        interactivePopGestureRecognizer?.isEnabled = false
    }

    private static var transitionKey = 0

    private var edgeTransition: UIPercentDrivenInteractiveTransition? {
        get { objc_getAssociatedObject(self, &Self.transitionKey) as? UIPercentDrivenInteractiveTransition }
        set { objc_setAssociatedObject(self, &Self.transitionKey, newValue, .OBJC_ASSOCIATION_RETAIN) }
    }

    @objc private func handleEdgeBackSwipe(_ pan: UIScreenEdgePanGestureRecognizer) {
        let width = max(view.bounds.width, 1)
        let progress = min(max(pan.translation(in: view).x / width, 0), 1)

        switch pan.state {
        case .began:
            guard viewControllers.count > 1 else { return }
            let transition = UIPercentDrivenInteractiveTransition()
            edgeTransition = transition
            // Il delegato di SwiftUI viene sostituito solo per la durata del
            // trascinamento e poi rimesso al suo posto.
            EdgeBackDelegate.shared.previous = delegate
            EdgeBackDelegate.shared.transition = transition
            delegate = EdgeBackDelegate.shared
            popViewController(animated: true)
        case .changed:
            edgeTransition?.update(progress)
        case .ended, .cancelled:
            let velocity = pan.velocity(in: view).x
            // Basta un terzo della strada o un colpetto deciso.
            if progress > 0.3 || velocity > 700 {
                edgeTransition?.finish()
            } else {
                edgeTransition?.cancel()
            }
            edgeTransition = nil
            EdgeBackDelegate.shared.transition = nil
            transitionCoordinator?.animate(alongsideTransition: nil) { [weak self] _ in
                self?.delegate = EdgeBackDelegate.shared.previous
                EdgeBackDelegate.shared.previous = nil
            }
        default:
            break
        }
    }
}

extension UINavigationController: @retroactive UIGestureRecognizerDelegate {

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // Solo se c'è una pagina da cui tornare e nessuna transizione in corso.
        viewControllers.count > 1 && edgeTransition == nil
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        false
    }

    /// Il ritorno vince su qualunque altro gesto della pagina: gli altri
    /// riconoscitori (scorrimento della lista, gesti SwiftUI sulle righe)
    /// aspettano che questo fallisca prima di partire. Un tocco lontano dal
    /// bordo lo fa fallire subito, quindi nulla viene rallentato; un tocco sul
    /// bordo sopra una riga di brano, che prima veniva mangiato dalla riga,
    /// ora torna indietro. È lo stesso vincolo che UIKit impone al proprio
    /// riconoscitore di sistema.
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        !(other is UITapGestureRecognizer)
    }
}

/// Fornisce la transizione interattiva al controller mentre il dito trascina.
private final class EdgeBackDelegate: NSObject, UINavigationControllerDelegate {

    static let shared = EdgeBackDelegate()
    var transition: UIPercentDrivenInteractiveTransition?
    weak var previous: UINavigationControllerDelegate?

    func navigationController(
        _ navigationController: UINavigationController,
        interactionControllerFor animationController: UIViewControllerAnimatedTransitioning
    ) -> UIViewControllerInteractiveTransitioning? {
        transition
    }

    func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from fromVC: UIViewController,
        to toVC: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        // Solo il ritorno guidato dal dito usa un animatore nostro; il resto
        // resta al sistema.
        transition == nil ? nil : EdgeBackAnimator()
    }
}

/// Scorrimento della pagina verso destra, con quella sotto che entra da
/// sinistra: la stessa geometria del ritorno di sistema.
private final class EdgeBackAnimator: NSObject, UIViewControllerAnimatedTransitioning {

    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval { 0.32 }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let from = context.view(forKey: .from), let to = context.view(forKey: .to) else {
            context.completeTransition(false)
            return
        }
        let container = context.containerView
        let width = container.bounds.width
        container.insertSubview(to, belowSubview: from)
        to.frame = container.bounds
        to.transform = CGAffineTransform(translationX: -width * 0.3, y: 0)

        let dim = UIView(frame: container.bounds)
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        container.insertSubview(dim, aboveSubview: to)

        UIView.animate(
            withDuration: transitionDuration(using: context),
            delay: 0,
            options: [.curveLinear]
        ) {
            from.transform = CGAffineTransform(translationX: width, y: 0)
            to.transform = .identity
            dim.alpha = 0
        } completion: { _ in
            dim.removeFromSuperview()
            from.transform = .identity
            to.transform = .identity
            context.completeTransition(!context.transitionWasCancelled)
        }
    }
}
