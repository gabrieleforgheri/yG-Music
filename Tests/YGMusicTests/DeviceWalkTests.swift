import XCTest
@testable import YGMusic

/// Giro dell'app vera sull'iPhone: le prove d'interfaccia lì non si installano (Apple ID
/// gratuito), ma le prove unitarie girano dentro l'app, con la sessione che c'è. Questa
/// esegue i passi di `WALK` e allega le schermate (`Scripts/walk_device.sh`).
///   wait:3;shot:home;tap:Impostazioni;dump:voci
/// Senza `WALK` non fa niente.
@MainActor
final class DeviceWalkTests: XCTestCase {

    private var window: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }

    /// Le voci di accessibilità sullo schermo, in ordine.
    private func elements(_ root: NSObject, into out: inout [NSObject], depth: Int = 0) {
        guard depth < 60 else { return }
        if root.isAccessibilityElement { out.append(root); return }
        // i contenitori con un identificativo (il mini player) si toccano per nome
        if !Self.identifier(root).isEmpty { out.append(root) }
        if let view = root as? UIView, view.isHidden || view.alpha < 0.01 { return }
        if let listed = root.accessibilityElements as? [NSObject], !listed.isEmpty {
            listed.forEach { elements($0, into: &out, depth: depth + 1) }
            return
        }
        let count = root.accessibilityElementCount()
        if count != NSNotFound, count > 0 {
            for i in 0..<count {
                if let e = root.accessibilityElement(at: i) as? NSObject { elements(e, into: &out, depth: depth + 1) }
            }
            return
        }
        (root as? UIView)?.subviews.forEach { elements($0, into: &out, depth: depth + 1) }
    }

    private static func identifier(_ e: NSObject) -> String {
        (e as? UIAccessibilityIdentification)?.accessibilityIdentifier ?? ""
    }

    private func visible() -> [NSObject] {
        var out: [NSObject] = []
        // l'ultima finestra presentata sta sopra
        if let window { elements(window, into: &out) }
        return out
    }

    /// A un punto per pixel: basta per guardarle e pesano un nono.
    private static func snapshot(_ window: UIWindow?, scale: CGFloat = 1) -> UIImage {
        guard let window else { return UIImage() }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func attach(_ name: String, _ make: () -> XCTAttachment) {
        let a = make()
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testWalk() async throws {
        guard let walk = ProcessInfo.processInfo.environment["WALK"], !walk.isEmpty else { return }
        // SwiftUI costruisce le voci di accessibilità solo se qualcuno le chiede: lo si
        // dichiara come fanno le prove d'interfaccia (solo qui, nel codice di prova)
        if let lib = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW), let sym = dlsym(lib, "_AXSSetAutomationEnabled") {
            unsafeBitCast(sym, to: (@convention(c) (Int32) -> Void).self)(1)
        }
        for step in walk.split(separator: ";") {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            let arg = parts.count > 1 ? parts[1] : ""
            switch parts[0] {
            case "wait":
                try await Task.sleep(for: .seconds(Double(arg) ?? 1))
            case "shot":
                guard let window else { continue }
                attach(arg) { XCTAttachment(image: Self.snapshot(window)) }
            case "dump":
                let text = visible().map { "\($0.accessibilityLabel ?? "-") | \(Self.identifier($0)) | \($0.accessibilityFrame.integral)" }
                attach(arg + ".txt") { XCTAttachment(string: text.joined(separator: "\n")) }
            case "tap":
                // `etichetta` oppure `etichetta#2` per la seconda con quel nome
                let bits = arg.split(separator: "#").map(String.init)
                let nth = bits.count > 1 ? (Int(bits[1]) ?? 1) - 1 : 0
                let hits = visible().filter { $0.accessibilityLabel == bits[0] || Self.identifier($0) == bits[0] }
                XCTAssertTrue(hits.indices.contains(nth), "Niente da toccare: \(arg)")
                if hits.indices.contains(nth) { _ = hits[nth].accessibilityActivate() }
                try await Task.sleep(for: .seconds(1.5))
            case "type":
                // scrive nel campo che ha il fuoco, o nel primo sullo schermo (`type:top 50 italia`)
                func fields(_ v: UIView) -> [UITextField] { ((v as? UITextField).map { [$0] } ?? []) + v.subviews.flatMap(fields) }
                let all = window.map(fields) ?? []
                XCTAssertFalse(all.isEmpty, "Nessun campo in cui scrivere")
                (all.first(where: \.isFirstResponder) ?? all.first)?.insertText(arg)
                try await Task.sleep(for: .seconds(1))
            case "scroll":
                // la lista più grande sullo schermo, giù di tanti punti
                func scrolls(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(scrolls) }
                let biggest = window.map(scrolls)?.filter { $0.window != nil && $0.contentSize.height > $0.bounds.height }
                    .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
                if let biggest {
                    let y = min(max(0, biggest.contentOffset.y + (Double(arg) ?? 600)), biggest.contentSize.height - biggest.bounds.height + biggest.adjustedContentInset.bottom)
                    biggest.setContentOffset(CGPoint(x: 0, y: y), animated: false)
                }
                try await Task.sleep(for: .seconds(1))
            case "canvas":
                // il brano con questo titolo ha un Canvas? (`canvas:Titolo`)
                struct Payload: Decodable { let url: URL? }
                guard let credentials = CredentialStore.load() else { continue }
                let client = SubsonicClient(credentials: credentials)
                let songs = (try? await client.search(arg))?.songs ?? []
                for song in songs.prefix(5) {
                    let url = (try? await RuscelloClient(subsonic: client).get("brano/\(song.id)/canvas", as: Payload.self))?.url
                    print("CONNECT canvas \(song.title) - \(song.artist ?? "") [\(song.id)]: \(url?.absoluteString ?? "nessuno")")
                }
            case "stream":
                // quanto ci mette un brano ad arrivare (`stream:Titolo`): prima risposta e file intero
                guard let credentials = CredentialStore.load() else { continue }
                let client = SubsonicClient(credentials: credentials)
                guard let song = (try? await client.search(arg))?.songs.first,
                      var url = client.streamURL(for: song.id, quality: .lossless) else { continue }
                url.append(queryItems: [URLQueryItem(name: "ahead", value: "1")])
                let start = Date()
                let delegate = StreamTimer(start: start)
                let (data, response) = try await URLSession.shared.data(from: url, delegate: delegate)
                print("CONNECT stream \(song.title) - \(song.artist ?? ""): prima risposta \(String(format: "%.1f", delegate.first ?? -1)) s, \(data.count / 1_000_000) MB in \(String(format: "%.1f", -start.timeIntervalSinceNow)) s, \(response.mimeType ?? "?")")
            case "play":
                // quanto ci mette a partire un brano e se poi fila liscio (`play:Titolo`), in sessione privata
                guard let credentials = CredentialStore.load(), let player = ConnectService.shared.player,
                      let song = (try? await SubsonicClient(credentials: credentials).search(arg))?.songs.first else { continue }
                PrivateSession.shared.set(true)
                let start = Date()
                player.play(songs: [song], context: .none)
                var first: Double?
                var last = player.elapsed
                var lastMove = Date()
                var worst = 0.0
                var jumps: [String] = []
                var arrived: Double?
                while -start.timeIntervalSinceNow < 90 {
                    try await Task.sleep(for: .milliseconds(100))
                    // il file intero è arrivato: da qui suona il motore
                    if arrived == nil, AudioCache.shared.has(song, quality: .lossless) { arrived = -start.timeIntervalSinceNow }
                    let t = player.elapsed
                    if t != last {
                        if first == nil, t > 0.3 { first = -start.timeIntervalSinceNow }
                        // il tempo deve crescere di quanto passa: un salto è il passaggio al file fatto male
                        let step = t - last, real = -lastMove.timeIntervalSinceNow
                        if first != nil, abs(step - real) > 0.35 { jumps.append(String(format: "a %.1f s: %+.2f in %.2f", -start.timeIntervalSinceNow, step, real)) }
                        if first != nil { worst = max(worst, real) }
                        last = t
                        lastMove = Date()
                    }
                }
                player.pause()
                PrivateSession.shared.set(false)
                print("CONNECT play \(song.title) - \(song.artist ?? ""): parte dopo \(String(format: "%.1f", first ?? -1)) s, file intero dopo \(String(format: "%.1f", arrived ?? -1)) s, a 90 s è a \(String(format: "%.1f", player.elapsed)), fermo più lungo \(String(format: "%.2f", worst)) s, salti: \(jumps)")
            case "netdrop":
                // la rete che cade, lenta e assente (`netdrop:http://ip-del-mac:8765|ricerca`), col proxy
                // Scripts/flaky_proxy.py che si rompe a comando: il brano deve restare, mai passare ad altri
                let bits = arg.split(separator: "|").map(String.init)
                guard bits.count == 2, let proxy = URL(string: bits[0]), var credentials = CredentialStore.load(),
                      let player = ConnectService.shared.player else { continue }
                let real = SubsonicClient(credentials: credentials)
                let songs = Array(((try? await real.search(bits[1]))?.songs ?? [])
                    .filter { !AudioCache.shared.has($0, quality: .lossless) && !AudioCache.shared.has($0, quality: .high) }.prefix(4))
                guard songs.count > 1 else { XCTFail("Brani non trovati"); continue }
                credentials.baseURL = proxy
                let savedClient = player.client, savedOffline = player.isOffline
                PrivateSession.shared.set(true)
                player.client = SubsonicClient(credentials: credentials)
                func control(_ path: String) async {
                    guard let url = URL(string: proxy.absoluteString + "/" + path) else { return }
                    _ = try? await URLSession.shared.data(from: url)
                }
                let start = Date()
                var log: [String] = []
                func watch(_ seconds: Double, _ phase: String) async throws {
                    let end = Date().addingTimeInterval(seconds)
                    while Date() < end {
                        let i = songs.firstIndex { $0.id == player.currentSong?.id } ?? -1
                        log.append(String(format: "%5.1f %@ brano %d playing %d buffering %d t %.1f", -start.timeIntervalSinceNow, phase, i, player.isPlaying ? 1 : 0, player.isBuffering ? 1 : 0, player.elapsed))
                        try await Task.sleep(for: .seconds(1))
                    }
                }
                // 1. la rete cade mentre il primo brano sta partendo e torna dopo 12 s
                player.play(songs: songs, context: .none)
                try await Task.sleep(for: .seconds(0.3))
                await control("__down?s=12")
                try await watch(2, "giù")
                attach("netdrop-giu") { XCTAttachment(image: Self.snapshot(window, scale: 3)) }
                try await watch(3, "giù")
                try await watch(17, "torna")
                attach("netdrop-tornata") { XCTAttachment(image: Self.snapshot(window)) }
                // 2. rete debole: 20 kB/s per 12 s su un brano nuovo
                player.next()
                await control("__slow?s=12&kbps=20")
                try await watch(16, "lenta")
                // 3. offline vero: nessuna rete per 20 s, il brano non è sul telefono
                player.isOffline = { true }
                await control("__down?s=40")
                player.next()
                try await Task.sleep(for: .seconds(0.8))
                attach("netdrop-offline") { XCTAttachment(image: Self.snapshot(window)) }
                try await watch(10, "offline")
                player.isOffline = savedOffline
                player.pause()
                player.client = savedClient
                PrivateSession.shared.set(false)
                print("CONNECT netdrop brani \(songs.map(\.title))")
                attach("netdrop.txt") { XCTAttachment(string: log.joined(separator: "\n")) }
            case "private":
                // quello che suona durante il giro non finisce nella cronologia dell'utente
                if arg == "on" { PrivateSession.shared.set(true) } else { PrivateSession.shared.set(false) }
            default:
                XCTFail("Passo sconosciuto: \(step)")
            }
        }
    }
}

/// Segna quando arriva la prima risposta del server.
private final class StreamTimer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let start: Date
    var first: Double?
    init(start: Date) { self.start = start }
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        first = metrics.transactionMetrics.last?.responseStartDate.map { $0.timeIntervalSince(start) }
    }
}
