import CryptoKit
import Foundation
import UIKit

/// Accesso con l'account yrb4g.com, per il server Ruscello di yG Music.
///
/// Il server apre il login di authentik, chiede conferma ("Collegare questo
/// iPhone?") e rimanda a `ygmusic://login?code=`; il codice, con la prova
/// PKCE, diventa una password per questo dispositivo (revocabile da
/// yrb4g.com/account/musica). Da lì in poi l'app è un client Subsonic come gli altri.
enum YrbLogin {

    static let server = URL(string: "https://music.yrb4g.com")!
    static let callbackScheme = "ygmusic"

    struct Start {
        let url: URL
        let verifier: String
    }

    static func start(deviceName: String = UIDevice.current.name) -> Start {
        let verifier = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }).base64URL
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var components = URLComponents(url: server.appendingPathComponent("auth/login"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "app", value: challenge),
            URLQueryItem(name: "nome", value: deviceName)
        ]
        return Start(url: components.url!, verifier: verifier)
    }

    /// Il codice dal ritorno `ygmusic://login?code=…`.
    static func code(from callback: URL) -> String? {
        guard callback.scheme == callbackScheme, callback.host == "login" else { return nil }
        return URLComponents(url: callback, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "code" }?.value
    }

    /// Scambia il codice con la password del dispositivo.
    static func credentials(code: String, verifier: String) async throws -> Credentials {
        var request = URLRequest(url: server.appendingPathComponent("auth/app/token"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["code": code, "verifier": verifier])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw SubsonicError.network(t("Il collegamento è scaduto: riprova."))
        }
        struct Answer: Decodable { let username: String; let password: String }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        return Credentials(baseURL: server, username: answer.username, password: answer.password, serverType: "ruscello")
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
