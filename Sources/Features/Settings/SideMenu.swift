import SwiftUI

/// Pannello del profilo: entra da sinistra sopra il contenuto, che resta
/// intravedibile sotto una velatura scura. Si chiude toccando fuori,
/// trascinando verso sinistra o scegliendo una voce.
struct SideMenu: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var connectivity: Connectivity

    @Binding var isOpen: Bool

    /// Spostamento durante il trascinamento, sommato alla posizione a riposo.
    @State private var dragOffset: CGFloat = 0

    private var panelWidth: CGFloat {
        min(UIScreen.main.bounds.width * 0.86, 360)
    }

    /// Da 0 (chiuso) a 1 (aperto), usato per la velatura.
    private var openness: CGFloat {
        guard isOpen else { return 0 }
        return max(0, 1 + dragOffset / panelWidth)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Color.black
                .opacity(0.6 * openness)
                .ignoresSafeArea()
                .onTapGesture { close() }
                .allowsHitTesting(isOpen)

            panel
                .frame(width: panelWidth)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Theme.Color.surface.ignoresSafeArea())
                .offset(x: isOpen ? dragOffset : -panelWidth)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            dragOffset = min(0, value.translation.width)
                        }
                        .onEnded { value in
                            if value.translation.width < -panelWidth / 3
                                || value.predictedEndTranslation.width < -panelWidth / 2 {
                                close()
                            } else {
                                withAnimation(Theme.Motion.sheet) { dragOffset = 0 }
                            }
                        }
                )
        }
        .animation(Theme.Motion.sheet, value: isOpen)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                ProfileAvatar(name: session.username, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.username)
                        .font(.system(size: 22, weight: .bold))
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

            Spacer(minLength: 0)

            HStack(spacing: 16) {
                summary(value: "\(library.likedSongs.count)", label: "Preferiti")
                summary(value: "\(library.playlists.count)", label: "Playlist")
                summary(value: "\(downloads.downloadedSongIds.count)", label: "Scaricati")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 28)
        }
    }

    private func summary(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.Color.textPrimary)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func open(_ route: Route) {
        close()
        navigator.open(route)
    }

    private func close() {
        withAnimation(Theme.Motion.sheet) {
            isOpen = false
            dragOffset = 0
        }
    }
}

/// Riga del pannello: icona sottile a sinistra, testo grande accanto.
private struct SideMenuRow: View {

    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 18) {
                Image(systemName: symbol)
                    .font(.system(size: 21))
                    .frame(width: 26)
                Text(title)
                    .font(.system(size: 17))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.Color.textPrimary)
            .padding(.horizontal, 20)
            .frame(height: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
