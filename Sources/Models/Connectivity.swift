import Foundation
import Network
import SwiftUI

/// Sorveglia la raggiungibilità del server.
///
/// Non basta guardare la rete di sistema: il telefono può essere in Wi-Fi e il
/// server irraggiungibile lo stesso. Si combinano quindi lo stato della rete e
/// l'esito dell'ultima richiesta al server.
@MainActor
final class Connectivity: ObservableObject {

    /// Vero quando il server non risponde: l'app mostra solo i contenuti scaricati.
    @Published private(set) var isOffline = false
    /// Vero mentre è in corso una verifica.
    @Published private(set) var isChecking = false

    var client: SubsonicClient? {
        didSet { Task { await check() } }
    }

    private let monitor = NWPathMonitor()
    private var hasNetwork = true
    /// Dati mobili (o hotspot): rete che costa, per la qualità dello streaming.
    @Published private(set) var isExpensive = false
    private var pollTask: Task<Void, Never>?

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                let available = path.status == .satisfied
                if self.isExpensive != path.isExpensive { self.isExpensive = path.isExpensive }
                let changed = available != self.hasNetwork
                self.hasNetwork = available
                if !available {
                    self.isOffline = true
                } else if changed {
                    // Tornata la rete, si riprova subito a contattare il server.
                    await self.check()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.gabrieleforghieri.ygmusic.connectivity"))
    }

    deinit {
        monitor.cancel()
        pollTask?.cancel()
    }

    /// Verifica il server una volta.
    @discardableResult
    func check() async -> Bool {
        guard let client else { return false }
        guard hasNetwork else {
            isOffline = true
            return false
        }
        isChecking = true
        defer { isChecking = false }

        do {
            try await client.ping()
            isOffline = false
            return true
        } catch {
            isOffline = true
            return false
        }
    }

    /// Segnala che una richiesta è fallita per motivi di rete.
    /// Serve a passare in modalità non in linea senza aspettare il controllo periodico.
    func reportFailure(_ error: Error) {
        guard let subsonic = error as? SubsonicError else { return }
        if case .network = subsonic { isOffline = true }
    }

    /// Riprova a intervalli finché il server non risponde.
    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self, await self.isOffline else { continue }
                await self.check()
            }
        }
    }
}
