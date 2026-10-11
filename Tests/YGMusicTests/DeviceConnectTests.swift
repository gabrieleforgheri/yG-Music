import XCTest
@testable import YGMusic

/// Connect contro il server vero, sull'iPhone: la prova fa la parte di un secondo
/// dispositivo (un "Mac") con le credenziali dell'app, e guarda cosa fa il telefono.
/// Suona qualche secondo in sessione privata. Solo con `CONNECT=1` (`Scripts/walk_device.sh`).
@MainActor
final class DeviceConnectTests: XCTestCase {

    private let mac = "prova-" + UUID().uuidString.lowercased()
    private var ruscello: RuscelloClient!
    /// Gli ultimi dispositivi visti dal finto Mac, e i comandi che ha ricevuto.
    private var devices: [String: [String: Any]] = [:]
    private var active: String?
    private var commands: [[String: Any]] = []
    private var stream: Task<Void, Never>?

    private var phone: String { ConnectService.shared.deviceId }
    private var player: PlayerEngine { ConnectService.shared.player! }

    private func listen() {
        let url = ruscello.url("connect", query: [
            URLQueryItem(name: "device", value: mac),
            URLQueryItem(name: "name", value: "Prova Connect"),
            URLQueryItem(name: "kind", value: "computer")
        ])!
        stream = Task {
            guard let (bytes, _) = try? await URLSession.shared.bytes(from: url) else { return }
            var event = ""
            do {
                for try await line in bytes.lines {
                    if line.hasPrefix("event:") { event = line.dropFirst(6).trimmingCharacters(in: .whitespaces) }
                    guard line.hasPrefix("data:"), let json = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any] else { continue }
                    if event == "command" { commands.append(json) }
                    if event == "devices" {
                        active = json["active"] as? String
                        devices = Dictionary(uniqueKeysWithValues: (json["devices"] as? [[String: Any]] ?? []).compactMap { d in (d["id"] as? String).map { ($0, d) } })
                    }
                }
            } catch {}
        }
    }

    private func post(_ path: String, _ body: [String: Any]) async {
        var request = URLRequest(url: ruscello.url(path)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await URLSession.shared.data(for: request)
    }

    /// Lo stato del finto Mac, come lo manda la webapp.
    private func macStatus(_ song: [String: Any], playing: Bool, claim: Bool, session: Bool = false) async {
        var body: [String: Any] = [
            "device": mac, "claim": claim, "sent": Date().timeIntervalSince1970 * 1000,
            "status": ["song": song, "playing": playing, "position": 5, "duration": 200, "session": 1, "volume": 1]
        ]
        if session {
            let entry: [String: Any] = ["key": 1, "song": song]
            body["session"] = ["q": ["list": [entry], "index": 0, "source": [entry], "shuffle": false], "context": ["kind": "queue", "title": "Prova"], "repeat": "off"]
        }
        await post("connect/stato", body)
    }

    private var last = ""
    private let began = Date()
    /// Ogni cambio di stato del telefono, con il tempo: per capire chi ha fermato cosa.
    private func trace() {
        let p = player
        let now = "suona=\(p.isPlaying) carica=\(p.isBuffering) telecomando=\(p.remote?.name ?? "-") attivo=\(active == phone ? "telefono" : active == mac ? "finto" : active ?? "-")"
        if now != last { print("CONNECT \(String(format: "%5.1f", -began.timeIntervalSinceNow)) \(now) t=\(String(format: "%.1f", p.elapsed))"); last = now }
    }

    private func wait(_ seconds: Double, until done: () -> Bool = { false }) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() { trace(); try? await Task.sleep(for: .milliseconds(100)) }
        trace()
    }

    private func phoneStatus() -> [String: Any]? { devices[phone]?["status"] as? [String: Any] }

    func testConnect() async throws {
        guard ProcessInfo.processInfo.environment["CONNECT"] == "1" else { return }
        let credentials = try XCTUnwrap(CredentialStore.load())
        ruscello = RuscelloClient(subsonic: SubsonicClient(credentials: credentials))
        PrivateSession.shared.set(true)
        defer { PrivateSession.shared.set(false) }
        listen()
        defer { stream?.cancel() }

        // il telefono c'è, con il brano della sessione ripresa
        await wait(15) { self.phoneStatus()?["song"] != nil }
        let song = try XCTUnwrap(phoneStatus()?["song"] as? [String: Any], "Il telefono non compare fra i dispositivi")
        print("CONNECT brano:", song["title"] ?? "?", "- attivo all'inizio:", active ?? "nessuno")

        // 1. un dispositivo in pausa non cattura il telefono
        await macStatus(song, playing: true, claim: true, session: true)
        await wait(4) { self.player.remote != nil }
        await macStatus(song, playing: false, claim: false)
        await wait(1)
        XCTAssertEqual(player.remote?.id, mac, "1a. col Mac che suona il telefono deve fare da telecomando")
        XCTAssertFalse(player.isPlaying, "1b. Mac in pausa: anche qui in pausa")

        // 2. il Mac suona: il telefono resta telecomando e non manda niente per 20 secondi
        await macStatus(song, playing: true, claim: true)
        await wait(20)
        XCTAssertEqual(active, mac, "2a. il telefono si è ripreso la musica da solo")
        XCTAssertEqual(player.remote?.id, mac, "2b. il telefono non è più telecomando")
        XCTAssertTrue(player.isPlaying, "2c. il telefono non segue il play del Mac")
        XCTAssertTrue(commands.isEmpty, "2d. comandi non chiesti al Mac: \(commands)")

        // 3. pausa dal telefono: va al Mac
        commands = []
        player.pause()
        await wait(5) { !self.commands.isEmpty }
        XCTAssertEqual(commands.first?["command"] as? String, "pause", "3. la pausa non è arrivata al Mac")
        await macStatus(song, playing: false, claim: false)
        await wait(2)
        XCTAssertEqual(player.remote?.id, mac, "3b. col Mac in pausa il telecomando deve restare")

        print("CONNECT --- 4")
        // 4. "Ascolta qui": la musica passa al telefono, con la sua coda
        player.playHere()
        await wait(25) { self.active == self.phone && self.phoneStatus()?["playing"] as? Bool == true }
        XCTAssertEqual(active, phone, "4a. il telefono non è diventato quello che suona")
        await macStatus(song, playing: false, claim: false)
        await wait(12) { self.player.elapsed > 6 }
        XCTAssertGreaterThan(player.elapsed, 6, "4b. l'audio sul telefono non avanza (fermo a \(player.elapsed))")
        XCTAssertNil(player.remote, "4c. il telefono è tornato telecomando")
        struct Session: Decodable { let session: ConnectSession? }
        let mine = try? await ruscello.get("connect/sessione", query: [URLQueryItem(name: "device", value: phone)], as: Session.self)
        XCTAssertEqual(mine?.session?.q.list.first?.song.id, song["id"] as? String, "4d. il server non ha la coda del telefono")

        print("CONNECT --- 5")
        // 5. dal telefono si passa la musica al Mac
        commands = []
        ConnectService.shared.transfer(to: mac)
        await wait(5) { !self.commands.isEmpty }
        XCTAssertEqual(commands.first?["command"] as? String, "take", "5a. il passaggio non è arrivato al Mac")
        XCTAssertEqual((commands.first?["value"] as? [String: Any])?["from"] as? String, phone, "5b. da chi prendere la musica")
        await macStatus(song, playing: true, claim: true, session: true)
        await wait(8) { self.player.remote != nil }
        XCTAssertEqual(player.remote?.id, mac, "5c. il telefono non si è fermato quando il Mac ha preso la musica")

        print("CONNECT --- 6")
        // 6. dal Mac si sceglie l'iPhone
        await post("connect/comando", ["target": phone, "command": "take", "value": ["from": mac], "from": mac])
        await wait(25) { self.active == self.phone && self.player.remote == nil }
        XCTAssertEqual(active, phone, "6a. il telefono non ha preso la musica")
        await macStatus(song, playing: false, claim: false)
        let before = player.elapsed
        await wait(10) { self.player.elapsed > before + 3 }
        XCTAssertGreaterThan(player.elapsed, before + 3, "6b. l'audio sul telefono non avanza")

        player.pause()
        await wait(1)
    }
}
