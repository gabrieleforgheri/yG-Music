import XCTest
@testable import Navify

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
                // a un punto per pixel: basta per guardarle e pesano un nono
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                attach(arg) { XCTAttachment(image: image) }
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
            case "private":
                // quello che suona durante il giro non finisce nella cronologia dell'utente
                if arg == "on" { PrivateSession.shared.set(true) } else { PrivateSession.shared.set(false) }
            default:
                XCTFail("Passo sconosciuto: \(step)")
            }
        }
    }
}
