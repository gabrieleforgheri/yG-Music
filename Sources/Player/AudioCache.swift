import Foundation

/// I file da suonare: il motore (`GaplessPlayer`) legge solo file interi su disco, quindi
/// un brano non scaricato si prende tutto dal server prima di partire, e il successivo
/// in anticipo mentre suona questo.
@MainActor
final class AudioCache {
    static let shared = AudioCache()

    private let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("riproduzione", isDirectory: true)
    private var inFlight: [String: Task<URL, Error>] = [:]
    /// ponytail: tetto a numero di file, non a spazio; a misura se i FLAC lo riempiono troppo.
    private let keep = 12

    init() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Il file del brano, dalla cache o dal server. `ahead`: chiesto in anticipo, per
    /// le statistiche di Ruscello non è un ascolto.
    func file(for song: Song, quality: AudioQuality, client: SubsonicClient, ahead: Bool = false, isPrivate: Bool = false) async throws -> URL {
        let name = "\(song.id)-\(quality.rawValue)"
        if let hit = cached(name) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: hit.path)
            return hit
        }
        if let task = inFlight[name] { return try await task.value }
        guard var source = client.streamURL(for: song.id, quality: quality) else { throw URLError(.badURL) }
        if ahead { source.append(queryItems: [URLQueryItem(name: "ahead", value: "1")]) }
        if isPrivate { source.append(queryItems: [URLQueryItem(name: "privata", value: "1")]) }
        let directory = self.directory
        let task = Task<URL, Error> {
            let (temporary, response) = try await URLSession.shared.download(from: source)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                try? FileManager.default.removeItem(at: temporary)
                throw URLError(.badServerResponse)
            }
            // l'estensione conta: dice al decodificatore che formato è
            let ext = DownloadManager.fileExtension(for: song, quality: quality, response: http)
            let destination = directory.appendingPathComponent("\(name).\(ext)")
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
            return destination
        }
        inFlight[name] = task
        defer { inFlight[name] = nil }
        let url = try await task.value
        trim()
        return url
    }

    /// Vero se il brano è già qui a questa qualità: parte senza attesa.
    func has(_ song: Song, quality: AudioQuality) -> Bool {
        cached("\(song.id)-\(quality.rawValue)") != nil
    }

    private func cached(_ name: String) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.first { $0.deletingPathExtension().lastPathComponent == name }
    }

    /// Restano i più recenti.
    private func trim() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let date = { (url: URL) in (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        for old in files.sorted(by: { date($0) > date($1) }).dropFirst(keep) {
            try? FileManager.default.removeItem(at: old)
        }
    }
}
