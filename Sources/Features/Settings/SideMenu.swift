import SwiftUI

/// Pannello del profilo.
///
/// Non si sovrappone al contenuto: sta a sinistra della pagina e, aprendosi,
/// spinge tutto il resto verso destra, come se la schermata principale
/// scorresse di lato. È il comportamento dell'originale.
struct SideMenuContainer<Content: View>: View {

    @EnvironmentObject private var navigator: Navigator

    @ViewBuilder var content: () -> Content

    /// Spostamento in corso durante il trascinamento, sommato alla posizione.
    /// Trascinamento dal bordo per aprire (guidato dal riconoscitore UIKit).
    @State private var dragOffset: CGFloat = 0
    /// Dito sulla pagina oscurata per richiudere: si azzera da solo.
    @GestureState(initialValue: AxisDrag(), resetTransaction: Transaction(animation: Theme.Motion.sheet))
    private var closePan: AxisDrag

    private var panelWidth: CGFloat {
        min(UIScreen.main.bounds.width * 0.78, 330)
    }

    /// Da 0 (chiuso) a 1 (aperto), tenendo conto del trascinamento in corso.
    private var progress: CGFloat {
        let base = navigator.isSideMenuOpen ? panelWidth : 0
        let closing = min(0, closePan.horizontal)
        return min(max((base + dragOffset + closing) / panelWidth, 0), 1)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Theme.Color.surface.ignoresSafeArea()

            SideMenuPanel()
                .frame(width: panelWidth)
                .offset(x: -panelWidth * (1 - progress))
                // Scorrendo verso sinistra sul pannello stesso si richiude.
                // Il contorno pieno serve perché anche gli spazi vuoti fra le
                // voci ricevano il tocco.
                .contentShape(Rectangle())
                // Con precedenza sulle voci: un trascinamento non deve far
                // scattare il pulsante sotto il dito; un tocco fermo sì.
                .highPriorityGesture(closeGesture)

            // Contenuto e velatura viaggiano insieme in un unico livello:
            // la velatura è un fratello, non un overlay spostato di nuovo,
            // così resta in sincrono e non finisce mai sopra il pannello.
            ZStack {
                content()
                    .disabled(progress > 0.5)

                // La velatura resta sempre nell'albero: se compare solo a
                // menu aperto, entra di colpo alla sua opacità finale mentre
                // il pannello sta ancora scorrendo, e si vede sfalsata.
                Color.black
                    .opacity(0.45 * progress)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close() }
                    // Trascinare a sinistra sulla pagina oscurata richiude.
                    .gesture(closeGesture)
                    .allowsHitTesting(progress > 0.01)
            }
            .offset(x: panelWidth * progress)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // L'apertura dal bordo è un riconoscitore UIKit di bordo schermo, che
        // non compete con il ritorno indietro delle pagine interne: il gesto
        // generico che stava qui prima intercettava ogni trascinamento
        // dell'app, e il ritorno dal bordo falliva quasi sempre.
        .background(EdgeOpenRecognizer(isEnabled: !navigator.isSideMenuOpen) { translation, ended, predicted in
            if ended {
                let shouldOpen = translation > panelWidth / 4 || predicted > panelWidth / 2
                dragOffset = 0
                withAnimation(Theme.Motion.sheet) { navigator.isSideMenuOpen = shouldOpen }
            } else {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { dragOffset = max(0, translation) }
            }
        })
        .animation(Theme.Motion.sheet, value: navigator.isSideMenuOpen)
    }

    /// Chiusura trascinando verso sinistra, attiva solo a pannello aperto.
    private var closeGesture: some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($closePan) { value, state, transaction in
                transaction.disablesAnimations = true
                state.update(with: value)
            }
            .onEnded { value in
                guard AxisDrag.axis(of: value) == .horizontal else { return }
                let shouldStayOpen = value.translation.width > -panelWidth / 4
                    && value.predictedEndTranslation.width > -panelWidth / 2
                withAnimation(Theme.Motion.sheet) { navigator.isSideMenuOpen = shouldStayOpen }
            }
    }

    private func close() {
        dragOffset = 0
        withAnimation(Theme.Motion.sheet) { navigator.isSideMenuOpen = false }
    }
}

/// Contenuto del pannello: profilo in alto, voci al centro, contatori in fondo.
struct SideMenuPanel: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var connectivity: Connectivity
    @ObservedObject private var news = NewsStore.shared
    @ObservedObject private var privateSession = PrivateSession.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                ProfileAvatar(name: session.username, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.username)
                        .font(Typography.system(22, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                    Text(session.client?.server.baseURL.host ?? "")
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 22)

            Divider().overlay(Theme.Color.divider)

            // Statistiche e cronologia vivono sul server: senza collegamento
            // mostrerebbero solo zeri, quindi restano nascoste.
            if !connectivity.isOffline {
                if session.isRuscello {
                    SideMenuRow(symbol: "bell", title: "Novità", trailing: news.hasNews ? .dot : nil) {
                        open(.whatsNew)
                    }
                }
                SideMenuRow(symbol: "chart.line.uptrend.xyaxis", title: "Statistiche di ascolto") {
                    open(.listeningStats)
                }
                SideMenuRow(symbol: "clock.arrow.circlepath", title: "Ascoltati di recente") {
                    open(.recentlyPlayed)
                }
            }
            SideMenuRow(symbol: "arrow.down.circle", title: "Contenuti scaricati") {
                open(.downloads)
            }
            SideMenuRow(symbol: "gearshape", title: "Impostazioni e privacy") {
                open(.settings)
            }
            .accessibilityIdentifier("menu.settings")

            if session.isRuscello {
                // solo su questo telefono, 6 ore: quello che suona non conta
                SideMenuRow(symbol: "lock", title: "Sessione privata", trailing: privateSession.isOn ? .check : nil) {
                    privateSession.set(!privateSession.isOn)
                    withAnimation(Theme.Motion.sheet) { navigator.isSideMenuOpen = false }
                }
                SideMenuRow(symbol: "key", title: "Password per le app") { openURL(URL(string: "https://yrb4g.com/account/musica")!) }
                SideMenuRow(symbol: "arrow.up.right.square", title: "Il tuo account yG") { openURL(URL(string: "https://yrb4g.com/account")!) }
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 22) {
                summary(value: "\(library.likedSongs.count)", label: "Preferiti")
                summary(value: "\(library.playlists.count)", label: "Playlist")
                summary(value: "\(downloads.downloadedSongIds.count)", label: "Scaricati")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Numero e didascalia su una riga sola, così le tre voci restano
    /// allineate fra loro invece di sbandare ciascuna nella propria colonna.
    private func summary(value: String, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .font(Typography.system(16, .bold))
                .foregroundStyle(Theme.Color.textPrimary)
                .monospacedDigit()
            Text(t(label))
                .font(Typography.caption)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .fixedSize()
    }

    @Environment(\.openURL) private var openURL

    private func open(_ route: Route) {
        withAnimation(Theme.Motion.sheet) { navigator.isSideMenuOpen = false }
        navigator.open(route)
    }
}

/// Riga del pannello: icona sottile a sinistra, testo grande accanto.
private struct SideMenuRow: View {

    enum Trailing { case dot, check }

    let symbol: String
    let title: String
    /// Pallino delle novità o spunta di una voce accesa.
    var trailing: Trailing? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 18) {
                Image(systemName: symbol)
                    .font(Typography.system(21))
                    .frame(width: 26)
                Text(t(title))
                    .font(Typography.system(17))
                    .lineLimit(1)
                Spacer(minLength: 0)
                switch trailing {
                case .dot: Circle().fill(Color(hex: 0x1E5BFF)).frame(width: 8, height: 8)
                case .check: Image(systemName: "checkmark").font(Typography.system(15, .bold)).foregroundStyle(Theme.Color.accent)
                case nil: EmptyView()
                }
            }
            .foregroundStyle(Theme.Color.textPrimary)
            .padding(.horizontal, 20)
            .frame(height: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
