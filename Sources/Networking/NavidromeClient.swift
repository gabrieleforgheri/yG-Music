import Foundation

/// Accesso all'API nativa di Navidrome, per le poche cose che il protocollo
/// Subsonic non prevede.
///
/// Subsonic non ha un modo per caricare la copertina di una playlist: Navidrome
/// lo espone su una sua rotta, con un'autenticazione diversa da quella Subsonic.
/// Il resto dell'app continua a parlare Subsonic.
actor NavidromeClient {

    private let baseURL: URL
    private let username: String
    private let password: String

    /// Sessione aperta con l'API nativa: scade, quindi si rinnova quando serve.
    private var token: String?
    private var clientId: String?

    init(credentials: Credentials) {
        baseURL = credentials.baseURL
        username = credentials.username
        password = credentials.password
    }

    // MARK: Autenticazione

    private struct LoginResponse: Decodable {
        let id: String
        let token: String
    }

    private func authenticate() async throws -> (token: String, clientId: String) {
        if let token, let clientId { return (token, clientId) }

        var request = URLRequest(url: baseURL.appendingPathComponent("auth/login"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(
            withJSONObject: ["username": username, "password": password]
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SubsonicError.server(code: 40, message: "Accesso non riuscito.")
        }
        let decoded = try JSONDecoder().decode(LoginResponse.self, from: data)
        token = decoded.token
        clientId = decoded.id
        return (decoded.token, decoded.id)
    }

    /// Dimentica la sessione: alla prossima richiesta se ne apre una nuova.
    private func invalidate() {
        token = nil
        clientId = nil
    }

    // MARK: Copertina di una playlist

    /// Carica l'immagine di copertina di una playlist.
    /// L'immagine va inviata come modulo, nel campo `image`.
    func uploadPlaylistImage(_ data: Data, playlistId: String, fileName: String = "cover.jpg") async throws {
        do {
            try await performUpload(data, playlistId: playlistId, fileName: fileName)
        } catch let error as SubsonicError {
            // Un rifiuto per credenziali scadute merita un secondo tentativo.
            guard case .server(let code, _) = error, code == 40 else { throw error }
            invalidate()
            try await performUpload(data, playlistId: playlistId, fileName: fileName)
        }
    }

    /// Toglie la copertina personalizzata: la playlist torna al mosaico
    /// costruito dal server con le copertine dei brani.
    func removePlaylistImage(playlistId: String) async throws {
        do {
            try await performRemoval(playlistId: playlistId)
        } catch let error as SubsonicError {
            guard case .server(let code, _) = error, code == 40 else { throw error }
            invalidate()
            try await performRemoval(playlistId: playlistId)
        }
    }

    private func performRemoval(playlistId: String) async throws {
        let (token, clientId) = try await authenticate()

        var request = URLRequest(
            url: baseURL.appendingPathComponent("api/playlist/\(playlistId)/image")
        )
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "x-nd-authorization")
        request.setValue(clientId, forHTTPHeaderField: "x-nd-client-unique-id")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SubsonicError.unexpectedPayload }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw SubsonicError.server(code: 40, message: "Sessione scaduta.")
            }
            let message = String(data: data, encoding: .utf8) ?? ""
            throw SubsonicError.server(
                code: http.statusCode,
                message: message.isEmpty ? "Rimozione non riuscita." : message
            )
        }
    }

    private func performUpload(_ data: Data, playlistId: String, fileName: String) async throws {
        let (token, clientId) = try await authenticate()

        let boundary = "yGMusic-\(UUID().uuidString)"
        var request = URLRequest(
            url: baseURL.appendingPathComponent("api/playlist/\(playlistId)/image")
        )
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "x-nd-authorization")
        request.setValue(clientId, forHTTPHeaderField: "x-nd-client-unique-id")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append(
            "Content-Disposition: form-data; name=\"image\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!
        )
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (responseData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SubsonicError.unexpectedPayload
        }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw SubsonicError.server(code: 40, message: "Sessione scaduta.")
            }
            let message = String(data: responseData, encoding: .utf8) ?? ""
            throw SubsonicError.server(
                code: http.statusCode,
                message: message.isEmpty ? "Caricamento non riuscito." : message
            )
        }
    }
}
