import Foundation

/// L'API di yG Music su Ruscello (`/app/api/*`): quello che Subsonic non
/// prevede, come Home, mix, Smart Shuffle e Connect. Le credenziali sono le
/// stesse di Subsonic (password per il dispositivo, token + salt).
struct RuscelloClient: Sendable {

    let subsonic: SubsonicClient

    /// Niente cache forzata: queste risposte cambiano a ogni ascolto.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func url(_ path: String, query: [URLQueryItem] = []) -> URL? {
        var components = URLComponents(
            url: subsonic.server.baseURL.appendingPathComponent("app/api/\(path)"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = subsonic.freshAuthQuery() + query
        return components?.url
    }

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], as type: T.Type = T.self) async throws -> T {
        try await send("GET", path, query: query, as: type)
    }

    /// Una richiesta con corpo JSON facoltativo. 204 e corpo vuoto valgono come `EmptyPayload`.
    @discardableResult
    func send<T: Decodable>(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        json body: (any Encodable)? = nil,
        as type: T.Type
    ) async throws -> T {
        guard let url = url(path, query: query) else { throw SubsonicError.invalidServer }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        return try await perform(request, as: type)
    }

    /// Come `send`, quando la risposta non serve (204).
    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], json body: (any Encodable)? = nil) async throws {
        _ = try await send(method, path, query: query, json: body, as: EmptyPayload.self)
    }

    /// Un corpo binario, come la copertina di una playlist.
    func upload<T: Decodable>(_ path: String, data: Data, contentType: String, as type: T.Type) async throws -> T {
        guard let url = url(path) else { throw SubsonicError.invalidServer }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        return try await perform(request, as: type)
    }

    private func perform<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let data: Data
        let status: Int
        do {
            let (payload, response) = try await Self.session.data(for: request)
            data = payload
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
        } catch {
            if SubsonicClient.isCancellation(error) { throw CancellationError() }
            throw SubsonicError.network(error.localizedDescription)
        }
        guard (200..<300).contains(status) else { throw RuscelloError(status: status) }
        if data.isEmpty, let empty = EmptyPayload() as? T { return empty }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw SubsonicError.decoding(error.localizedDescription)
        }
    }

    // MARK: - Chi sono

    struct Me: Codable, Equatable {
        let username: String
        let admin: Bool
        let connect: Bool
        let explicit: Bool
        let searchTypingMs: Int?
        let likedGenresMin: Int?
        let likedGenresMax: Int?
        let avatar: String?

        enum CodingKeys: String, CodingKey {
            case username, admin, connect, explicit, searchTypingMs, likedGenresMin, likedGenresMax, avatar
            case avatarUrl = "avatar_url"
            case avatarURL
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            username = try container.decode(String.self, forKey: .username)
            admin = try container.decode(Bool.self, forKey: .admin)
            connect = try container.decode(Bool.self, forKey: .connect)
            explicit = try container.decode(Bool.self, forKey: .explicit)
            searchTypingMs = try container.decodeIfPresent(Int.self, forKey: .searchTypingMs)
            likedGenresMin = try container.decodeIfPresent(Int.self, forKey: .likedGenresMin)
            likedGenresMax = try container.decodeIfPresent(Int.self, forKey: .likedGenresMax)
            avatar = try container.decodeIfPresent(String.self, forKey: .avatar)
                ?? container.decodeIfPresent(String.self, forKey: .avatarUrl)
                ?? container.decodeIfPresent(String.self, forKey: .avatarURL)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(username, forKey: .username)
            try container.encode(admin, forKey: .admin)
            try container.encode(connect, forKey: .connect)
            try container.encode(explicit, forKey: .explicit)
            try container.encodeIfPresent(searchTypingMs, forKey: .searchTypingMs)
            try container.encodeIfPresent(likedGenresMin, forKey: .likedGenresMin)
            try container.encodeIfPresent(likedGenresMax, forKey: .likedGenresMax)
            try container.encodeIfPresent(avatar, forKey: .avatar)
        }

        init(
            username: String,
            admin: Bool,
            connect: Bool,
            explicit: Bool,
            searchTypingMs: Int? = nil,
            likedGenresMin: Int? = nil,
            likedGenresMax: Int? = nil,
            avatar: String? = nil
        ) {
            self.username = username
            self.admin = admin
            self.connect = connect
            self.explicit = explicit
            self.searchTypingMs = searchTypingMs
            self.likedGenresMin = likedGenresMin
            self.likedGenresMax = likedGenresMax
            self.avatar = avatar
        }
    }

    func me() async throws -> Me { try await get("io") }
}

/// Risposta HTTP non riuscita dell'API di yG Music: 401 credenziali,
/// 404 non trovato, 409 troppi elementi o Connect spento, 503 niente consigli.
struct RuscelloError: LocalizedError, Equatable {
    let status: Int
    var errorDescription: String? { "Il server ha risposto con codice \(status)." }
}
