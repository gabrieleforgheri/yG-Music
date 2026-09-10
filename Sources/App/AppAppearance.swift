import UIKit

/// Aspetto globale di UIKit, che SwiftUI eredita per navigazione e liste.
enum AppAppearance {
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
