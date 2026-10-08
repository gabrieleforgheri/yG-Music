import Combine
import Foundation
import UIKit

/// Connect di yG Music, come Spotify Connect (server: `src/connect.ts` di
/// Ruscello, client web: `lib/connect.svelte.ts`). Ogni app aperta è un
/// dispositivo dell'utente: vede gli altri, dice cosa suona e accetta i
/// comandi (play, pausa, avanti, indietro, salto, volume).
///
/// ponytail: prima parte. Manca il telecomando (questo telefono che fa da
/// copia di un altro che suona) e il passaggio della musica ("take"):
/// arrivano con la fase 4 del piano.
@MainActor
final class ConnectService: ObservableObject {

    static let shared = ConnectService()

    struct Status: Codable, Equatable {
        var song: Song?
        var playing: Bool
        var position: Double
        var duration: Double
        var at: Double?
        var session: Int?
        var volume: Double?
    }

    struct Device: Codable, Identifiable, Equatable {
        let id: String
        let name: String
        let kind: String
        let online: Bool?
        let status: Status?
    }

    /// Gli altri dispositivi aperti dell'utente.
    @Published private(set) var devices: [Device] = []
    /// Chi suona adesso (può essere questo).
    @Published private(set) var active: String?
    @Published private(set) var isConnected = false

    /// Identità di questo telefono, stabile fra un avvio e l'altro.
    let deviceId: String = {
        let key = "connect.dispositivo"
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        let fresh = UUID().uuidString.lowercased()
        UserDefaults.standard.set(fresh, forKey: key)
        return fresh
    }()

    var deviceName: String {
        get { UserDefaults.standard.string(forKey: "connect.nome") ?? UIDevice.current.name }
        set {
            let name = String(newValue.trimmingCharacters(in: .whitespaces).prefix(60))
            UserDefaults.standard.set(name.isEmpty ? nil : name, forKey: "connect.nome")
            restart()
        }
    }

    private var ruscello: RuscelloClient?
    private weak var player: PlayerEngine?
    private var enabled = false
    private var streamTask: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []
    private var heartbeat: Timer?
    /// Numero della sessione (coda, sorgente, ripetizione): cresce quando cambia.
    private var session = 0
    private var lastStarts = 0

    // MARK: Avvio

    /// Da chiamare quando cambiano sessione o preferenze dell'utente.
    func configure(ruscello: RuscelloClient?, enabled: Bool, player: PlayerEngine) {
        self.ruscello = ruscello
        self.player = player
        self.enabled = enabled && ruscello != nil
        observe(player)
        if self.enabled { start() } else { stop() }
    }

    /// Riapre il flusso se è caduto (ritorno in primo piano).
    func start() {
        guard enabled, streamTask == nil, let ruscello else { return }
        let query = [
            URLQueryItem(name: "device", value: deviceId),
            URLQueryItem(name: "name", value: deviceName),
            URLQueryItem(name: "kind", value: "phone")
        ]
        guard let url = ruscello.url("connect", query: query) else { return }
        streamTask = Task { [weak self] in
            await self?.run(url)
        }
    }

    func stop() {
        streamTask?.cancel()
        streamTask = nil
        isConnected = false
        devices = []
        active = nil
    }

    private func restart() {
        stop()
        start()
    }

    /// Legge il flusso di eventi del server (Server-Sent Events) finché resta aperto.
    private func run(_ url: URL) async {
        var request = URLRequest(url: url)
        request.timeoutInterval = 60 * 60 * 24
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            isConnected = true
            // alla (ri)connessione il server non sa cosa suona qui: glielo si dice
            report(withSession: true)
            var event = ""
            var data = ""
            for try await line in bytes.lines {
                if line.hasPrefix("event:") {
                    event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("data:") {
                    data += line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                }
                // `lines` salta le righe vuote: un evento è completo quando ha i dati
                if !event.isEmpty, !data.isEmpty {
                    handle(event: event, data: Data(data.utf8))
                    event = ""
                    data = ""
                }
            }
        } catch {}
        isConnected = false
        streamTask = nil
        guard !Task.isCancelled, enabled else { return }
        // caduto (Ruscello che si riavvia, rete): si riprova fra poco
        try? await Task.sleep(for: .seconds(5))
        if !Task.isCancelled { start() }
    }

    private func handle(event: String, data: Data) {
        switch event {
        case "devices":
            struct Payload: Decodable { let active: String?; let devices: [Device] }
            guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return }
            devices = payload.devices.filter { $0.id != deviceId }
            active = payload.active
        case "command":
            struct Command: Decodable { let command: String; let value: JSONValue? }
            guard let command = try? JSONDecoder().decode(Command.self, from: data) else { return }
            run(command.command, value: command.value)
        default:
            break
        }
    }

    // MARK: Comandi da un altro dispositivo

    private func run(_ command: String, value: JSONValue?) {
        guard let player else { return }
        switch command {
        case "play": player.resume()
        case "pause": player.pause()
        case "next": player.next()
        case "previous": player.previous()
        case "seek": player.seek(to: value?.number ?? 0)
        case "volume": player.volume = Float(value?.number ?? 1)
        default: break // "take" e "session": con il telecomando, fase 4
        }
    }

    // MARK: Lo stato di qui, agli altri

    private func observe(_ player: PlayerEngine) {
        guard observers.isEmpty else { return }
        // coda, sorgente o ripetizione cambiate: la sessione nuova, insieme allo stato
        Publishers.CombineLatest3(player.$queue, player.$context, player.$repeatMode)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _, _, _ in
                guard let self else { return }
                self.session += 1
                self.report(withSession: true)
            }
            .store(in: &observers)
        // play, pausa, brano, salto
        Publishers.CombineLatest4(player.$isPlaying, player.$currentIndex, player.$seeks, player.$starts)
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] _, _, _, _ in self?.report() }
            .store(in: &observers)
        // mentre suona, ogni tanto: chi guarda da un altro dispositivo non va alla deriva
        heartbeat = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.player?.isPlaying == true else { return }
                self.report()
            }
        }
    }

    private func report(withSession: Bool = false) {
        guard isConnected, let ruscello, let player else { return }
        // l'audio è appena partito qui: la musica è nostra (claim)
        let claim = player.isPlaying && player.starts != lastStarts
        lastStarts = player.starts
        let body = ConnectReport(
            device: deviceId,
            status: Status(
                song: player.currentSong,
                playing: player.isPlaying,
                position: player.elapsed,
                duration: player.duration,
                session: session,
                volume: Double(player.volume)
            ),
            claim: claim,
            sent: Date().timeIntervalSince1970 * 1000,
            session: withSession ? ConnectSession(player: player) : nil
        )
        Task { try? await ruscello.send("POST", "connect/stato", json: body) }
    }
}

private struct ConnectReport: Encodable {
    let device: String
    let status: ConnectService.Status
    let claim: Bool
    let sent: Double
    let session: ConnectSession?
}

/// La coda nel formato della webapp (`lib/queue.ts`), così un browser può
/// prendere la musica di questo telefono e viceversa.
struct ConnectSession: Codable {
    struct Entry: Codable {
        let key: Int
        let song: Song
        var manual: Bool?
    }
    struct Queue: Codable {
        let list: [Entry]
        let index: Int
        let source: [Entry]
        let shuffle: Bool
    }
    struct Context: Codable {
        let kind: String
        let title: String
        let id: String?
    }

    let q: Queue
    let context: Context
    let `repeat`: String

    @MainActor
    init(player: PlayerEngine) {
        self.init(queue: player.queue, index: player.currentIndex, source: player.sourceOrder,
                  manual: player.manualQueue, shuffle: player.shuffleEnabled,
                  context: player.context, repeatMode: player.repeatMode)
    }

    init(queue: [Song], index: Int, source: [Song], manual: [Song], shuffle: Bool,
         context: PlaybackContext, repeatMode: RepeatMode) {
        let manualIds = Set(manual.map(\.id))
        let list = queue.enumerated().map { i, song in
            Entry(key: i + 1, song: song, manual: i > index && manualIds.contains(song.id) ? true : nil)
        }
        q = Queue(list: list, index: index, source: source.enumerated().map { Entry(key: 100_000 + $0.offset, song: $0.element) }, shuffle: shuffle)
        self.context = Self.context(context)
        switch repeatMode {
        case .off: self.repeat = "off"
        case .all: self.repeat = "all"
        case .one: self.repeat = "one"
        }
    }

    /// I tipi di sorgente della webapp: album, playlist, artist, liked, search, genre, queue.
    static func context(_ c: PlaybackContext) -> Context {
        let kind: String
        switch c.kind {
        case .album: kind = "album"
        case .playlist: kind = "playlist"
        case .artist: kind = "artist"
        case .liked: kind = "liked"
        case .search: kind = "search"
        case .queue: kind = "queue"
        case .radio, .mix:
            // i mix di Ruscello sono pagine playlist; i generi della pagina Genere usano il nome come id
            if let id = c.id, id.hasPrefix("mx-") { kind = "playlist" } else if c.kind == .mix, c.id != nil { kind = "genre" } else { kind = "queue" }
        }
        return Context(kind: kind, title: c.title, id: c.id)
    }
}

/// Un valore JSON qualsiasi, per il `value` dei comandi.
enum JSONValue: Codable {
    case number(Double), string(String), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([String: JSONValue].self) { self = .object(v) }
        else { self = .array(try c.decode([JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }

    var number: Double? {
        switch self {
        case .number(let v): return v
        case .string(let v): return Double(v)
        default: return nil
        }
    }
}
