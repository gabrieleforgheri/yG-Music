import Combine
import Foundation
import UIKit

/// Connect di yG Music, come Spotify Connect (server: `src/connect.ts` di
/// Ruscello, client web: `lib/connect.svelte.ts`). Ogni app aperta è un
/// dispositivo dell'utente: vede gli altri, dice cosa suona e accetta i
/// comandi (play, pausa, avanti, indietro, salto, volume).
///
/// Suona uno solo alla volta: quando un altro parte, questo si ferma e
/// diventa una copia di lui (`PlayerEngine.remote`), e i comandi di qui vanno
/// a lui.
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
        get { UserDefaults.standard.string(forKey: "connect.nome") ?? Platform.deviceName }
        set {
            let name = String(newValue.trimmingCharacters(in: .whitespaces).prefix(60))
            UserDefaults.standard.set(name.isEmpty ? nil : name, forKey: "connect.nome")
            restart()
        }
    }

    private var ruscello: RuscelloClient?
    private(set) weak var player: PlayerEngine?
    /// Connect acceso per l'utente (le impostazioni, sul server).
    @Published private(set) var enabled = false
    private var streamTask: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []
    private var heartbeat: Timer?
    /// Numero della sessione (coda, sorgente, ripetizione): cresce quando cambia.
    private var session = 0
    private var lastStarts = 0
    /// Un "sto suonando io" è in viaggio verso il server.
    private var claiming = false
    private var recheck: Task<Void, Never>?
    private var sending: Task<Void, Never>?
    /// La sessione già copiata dal dispositivo che suona.
    private var mirrored = (device: "", session: -1)

    // MARK: Avvio

    /// Da chiamare quando cambiano sessione o preferenze dell'utente.
    func configure(ruscello: RuscelloClient?, enabled: Bool, player: PlayerEngine) {
        self.ruscello = ruscello
        self.player = player
        self.enabled = enabled && ruscello != nil
        player.sendRemote = { [weak self, weak player] name, value in
            guard let self, let id = player?.remote?.id else { return }
            self.command(id, name, value)
        }
        observe(player)
        if self.enabled { start() } else { stop() }
    }

    /// Riapre il flusso se è caduto (ritorno in primo piano).
    func start() {
        guard enabled, streamTask == nil, let ruscello else { return }
        let query = [
            URLQueryItem(name: "device", value: deviceId),
            URLQueryItem(name: "name", value: deviceName),
            URLQueryItem(name: "kind", value: Platform.isDesktop ? "computer" : "phone")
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
        recheck?.cancel()
        player?.endRemote()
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
            onDevices()
        case "command":
            run(data)
        default:
            break
        }
    }

    // MARK: Un altro suona: qui si fa da telecomando

    private func onDevices() {
        guard let player else { return }
        // qui la musica è appena partita: l'elenco può essere di prima che il server lo
        // sapesse. Lo si riguarda fra poco (se nel frattempo ne arriva uno nuovo, vale quello)
        let wait = 2.5 + player.startedAt.timeIntervalSinceNow
        recheck?.cancel()
        if claiming || wait > 0 {
            recheck = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(wait, 0.4)))
                if !Task.isCancelled { self?.onDevices() }
            }
            return
        }
        // Si diventa telecomando solo di chi sta suonando; lo si resta anche se poi va in
        // pausa (da qui la si fa ripartire). Un dispositivo rimasto in pausa non cattura
        // un'app appena aperta: lì play suona sul telefono, non su un browser che dorme.
        if let active, active != deviceId, let other = devices.first(where: { $0.id == active }), other.status?.song != nil,
           other.status?.playing == true || player.remote?.id == other.id {
            Task { await mirror(other) }
        } else {
            // la prossima volta la coda di chi suona si richiede da capo
            mirrored = ("", -1)
            player.endRemote()
        }
    }

    private struct SessionPayload: Decodable {
        let session: ConnectSession?
        let status: Status?
    }

    private func session(of device: String) async -> SessionPayload? {
        try? await ruscello?.get("connect/sessione", query: [URLQueryItem(name: "device", value: device)], as: SessionPayload.self)
    }

    private func mirror(_ d: Device) async {
        guard let player, let status = d.status else { return }
        // da qui in poi non si suona: il server deve saperlo, o quando si riprende la
        // musica non vedrebbe un "ho appena cominciato"
        if player.remote == nil { post(playing: false, claim: false, withSession: false) }
        let remote = PlayerEngine.Remote(id: d.id, name: d.name, kind: d.kind)
        player.mirror(remote, song: status.song, playing: status.playing, position: status.position, duration: status.duration)
        guard mirrored.device != d.id || mirrored.session != status.session ?? 0 else { return }
        mirrored = (d.id, status.session ?? 0)
        guard let s = await session(of: d.id)?.session, player.remote?.id == d.id else { return }
        player.mirrorSession(s)
        // durante l'attesa della coda può essere arrivata una pausa: vale l'ultimo stato
        let now = devices.first { $0.id == d.id }?.status ?? status
        player.mirror(remote, song: now.song, playing: now.playing, position: now.position, duration: now.duration)
    }

    /// Un comando a un altro dispositivo.
    func command<V: Encodable>(_ target: String, _ name: String, _ value: V) {
        guard let ruscello else { return }
        let body = ConnectCommand(target: target, command: name, value: value, from: deviceId)
        Task {
            do { try await ruscello.send("POST", "connect/comando", json: body) } catch { toast(t("Il dispositivo non risponde")) }
        }
    }

    /// "Suona su quel dispositivo", dall'elenco.
    func transfer(to target: String) {
        guard let player else { return }
        command(target, "take", ["from": player.remote?.id ?? deviceId])
    }

    // MARK: Comandi da un altro dispositivo

    private func run(_ data: Data) {
        struct Command: Decodable { let command: String; let value: JSONValue?; let from: String? }
        struct SessionValue: Decodable {
            struct Value: Decodable { let session: ConnectSession; let play: Bool? }
            let value: Value
        }
        struct TakeValue: Decodable {
            struct Value: Decodable { let from: String? }
            let value: Value?
        }
        let decoder = JSONDecoder()
        guard let player, let command = try? decoder.decode(Command.self, from: data) else { return }
        switch command.command {
        case "play": player.resume()
        case "pause": player.pause()
        case "next": player.next()
        case "previous": player.previous()
        case "seek": player.seek(to: command.value?.number ?? 0)
        case "volume": player.volume = Float(command.value?.number ?? 1)
        case "session":
            guard let v = (try? decoder.decode(SessionValue.self, from: data))?.value else { return }
            player.applySession(v.session, play: v.play ?? false)
        case "take":
            // "suona qui", scelto da un altro dispositivo: si prende la musica di chi suona
            guard let from = (try? decoder.decode(TakeValue.self, from: data))?.value?.from ?? command.from else { return }
            Task {
                guard let payload = await session(of: from), let s = payload.session else { return }
                var at = payload.status?.position ?? 0
                if let st = payload.status, st.playing, let since = st.at {
                    at += Date().timeIntervalSince1970 - since / 1000
                }
                player.takeOver(s, at: max(0, at))
            }
        default: break
        }
    }

    // MARK: Lo stato di qui, agli altri

    private func observe(_ player: PlayerEngine) {
        guard observers.isEmpty else { return }
        // coda, sorgente o ripetizione cambiate: la sessione nuova, insieme allo stato
        // anche quando si smette di fare da telecomando: la coda presa dall'altro ora è di qui
        Publishers.CombineLatest4(player.$q.map(\.list).removeDuplicates(), player.$context, player.$repeatMode, player.$remote.map { $0 == nil }.removeDuplicates())
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _, _, _, _ in
                // in copia la coda è quella di chi suona, non una sessione nuova di qui
                guard let self, self.player?.remote == nil else { return }
                self.session += 1
                self.report(withSession: true)
            }
            .store(in: &observers)
        // play, pausa, brano, salto
        Publishers.CombineLatest4(player.$isPlaying, player.$q.map(\.index).removeDuplicates(), player.$seeks, player.$starts)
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
        guard let player, player.remote == nil else { return }
        // l'audio è appena partito qui: la musica è nostra (claim)
        let claim = player.isPlaying && player.starts != lastStarts
        lastStarts = player.starts
        post(playing: player.isPlaying, claim: claim, withSession: withSession)
    }

    private func post(playing: Bool, claim: Bool, withSession: Bool) {
        guard isConnected, let ruscello, let player else { return }
        let body = ConnectReport(
            device: deviceId,
            status: Status(
                song: player.currentSong,
                playing: playing,
                position: player.elapsed,
                duration: player.duration,
                session: session,
                volume: Double(player.volume)
            ),
            claim: claim,
            // sent: il server scarta ciò che arriva dopo una notizia più nuova
            sent: Date().timeIntervalSince1970 * 1000,
            session: withSession ? ConnectSession(player: player) : nil
        )
        if claim { claiming = true }
        // Uno alla volta, nell'ordine: il server scarta ciò che arriva dopo una notizia più
        // nuova, e un "sto suonando io" superato dallo stato mandato subito dopo andava perso
        // (la musica restava dell'altro dispositivo, che poi fermava questo).
        let previous = sending
        sending = Task {
            await previous?.value
            try? await ruscello.send("POST", "connect/stato", json: body)
            if claim { claiming = false }
        }
    }
}

private struct ConnectCommand<V: Encodable>: Encodable {
    let target: String
    let command: String
    let value: V
    let from: String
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
    struct Context: Codable {
        let kind: String
        let title: String?
        let id: String?
    }

    let q: PlayQueue
    /// La webapp non li manda sempre.
    let context: Context?
    let `repeat`: String?

    var repeatMode: RepeatMode {
        switch `repeat` {
        case "all": return .all
        case "one": return .one
        default: return .off
        }
    }

    var playbackContext: PlaybackContext {
        guard let context else { return .none }
        let kind: PlaybackContext.Kind
        switch context.kind {
        case "album": kind = .album
        case "playlist": kind = .playlist
        case "artist": kind = .artist
        case "liked": kind = .liked
        case "search": kind = .search
        case "genre": kind = .mix
        default: kind = .queue
        }
        return PlaybackContext(kind: kind, title: context.title ?? PlaybackContext.none.title, id: context.id)
    }

    @MainActor
    init(player: PlayerEngine) {
        self.init(q: player.q, context: player.context, repeatMode: player.repeatMode)
    }

    init(q: PlayQueue, context: PlaybackContext, repeatMode: RepeatMode) {
        self.q = q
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
