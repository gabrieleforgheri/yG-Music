import Foundation
import SwiftUI

/// Stato di scaricamento di una raccolta (album, playlist, preferiti).
enum DownloadState: Equatable {
    case none
    /// Frazione completata, da 0 a 1.
    case inProgress(Double)
    case completed

    var isActive: Bool { if case .inProgress = self { return true }; return false }
}

/// Raccolta scaricata, con i dati che servono a mostrarla anche senza rete.
struct DownloadedCollection: Codable, Identifiable, Hashable {

    enum Kind: String, Codable {
        case album, playlist, liked

        var label: String {
            switch self {
            case .album: return "Album"
            case .playlist: return "Playlist"
            case .liked: return "Playlist"
            }
        }
    }

    let id: String
    let kind: Kind
    let title: String
    let subtitle: String
    let coverArt: String?
    var songIds: [String]
}

/// Gestisce le copie locali di brani e copertine, per l'ascolto senza rete.
///
/// Oltre ai file audio conserva un indice con i dati dei brani e delle raccolte:
/// senza di esso, a telefono scollegato, l'app saprebbe di avere dei file ma non
/// come si chiamano né a cosa appartengono.
@MainActor
final class DownloadManager: ObservableObject {

    /// Brani scaricati, per identificativo.
    @Published private(set) var songs: [String: Song] = [:]
    /// Raccolte scaricate, nell'ordine in cui sono state aggiunte.
    @Published private(set) var collections: [DownloadedCollection] = []
    /// Avanzamento per raccolta.
    @Published private(set) var collectionStates: [String: DownloadState] = [:]
    @Published private(set) var usedBytes: Int64 = 0

    var client: SubsonicClient?
    var quality: AudioQuality = .high

    private let root: URL
    private let audioDirectory: URL
    private let artworkDirectory: URL
    private let indexURL: URL
    private var tasks: [String: Task<Void, Never>] = [:]

    /// Estensioni provate quando non si conosce quella salvata.
    private static let knownExtensions = ["mp3", "flac", "m4a", "aac", "ogg", "opus", "wav"]

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = base.appendingPathComponent("Downloads", isDirectory: true)
        audioDirectory = root.appendingPathComponent("audio", isDirectory: true)
        artworkDirectory = root.appendingPathComponent("artwork", isDirectory: true)
        indexURL = root.appendingPathComponent("index.json")

        for directory in [root, audioDirectory, artworkDirectory] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        var mutableRoot = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableRoot.setResourceValues(values)

        loadIndex()
        recomputeUsedBytes()
    }

    // MARK: Interrogazioni

    var downloadedSongIds: Set<String> { Set(songs.keys) }
    var hasDownloads: Bool { !songs.isEmpty }

    func isDownloaded(_ song: Song) -> Bool { songs[song.id] != nil }
    func isDownloaded(songId: String) -> Bool { songs[songId] != nil }

    func state(forCollection id: String) -> DownloadState {
        collectionStates[id] ?? .none
    }

    /// Brani di una raccolta scaricata, nell'ordine salvato.
    func songs(inCollection id: String) -> [Song] {
        guard let collection = collections.first(where: { $0.id == id }) else { return [] }
        return collection.songIds.compactMap { songs[$0] }
    }

    /// File audio locale, se il brano è stato scaricato.
    func localURL(for songId: String) -> URL? {
        for ext in Self.knownExtensions {
            let candidate = audioDirectory.appendingPathComponent("\(songId).\(ext)")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    /// Copertina locale, salvata insieme ai brani perché sia visibile senza rete.
    func localArtworkURL(for coverArt: String?) -> URL? {
        guard let coverArt, !coverArt.isEmpty else { return nil }
        let candidate = artworkDirectory.appendingPathComponent("\(Self.safeName(coverArt)).jpg")
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    // MARK: Comandi

    func toggle(_ collection: DownloadedCollection, songs tracks: [Song]) {
        switch state(forCollection: collection.id) {
        case .completed:
            remove(collectionId: collection.id)
        case .inProgress:
            cancel(collectionId: collection.id)
        case .none:
            download(collection, songs: tracks)
        }
    }

    func download(_ collection: DownloadedCollection, songs tracks: [Song]) {
        guard !tracks.isEmpty, tasks[collection.id] == nil else { return }
        collectionStates[collection.id] = .inProgress(0)

        var record = collection
        record.songIds = tracks.map(\.id)
        upsert(record)

        tasks[collection.id] = Task {
            var completed = 0
            for track in tracks {
                if Task.isCancelled { break }
                await downloadSong(track)
                completed += 1
                collectionStates[collection.id] = .inProgress(Double(completed) / Double(tracks.count))
                // L'indice viene salvato a ogni brano: se l'app viene chiusa a metà
                // scaricamento, quello che è già su disco resta utilizzabile.
                saveIndex()
            }
            // La copertina della raccolta viene salvata a parte: senza rete
            // serve anche quando i brani hanno copertine proprie.
            await downloadArtwork(record.coverArt)

            tasks[collection.id] = nil
            if Task.isCancelled {
                collectionStates[collection.id] = .none
                removeRecord(collection.id)
            } else {
                let complete = tracks.allSatisfy { songs[$0.id] != nil }
                collectionStates[collection.id] = complete ? .completed : .none
                if complete {
                    Haptics.success()
                } else {
                    removeRecord(collection.id)
                    Haptics.warning()
                }
            }
            saveIndex()
            recomputeUsedBytes()
        }
    }

    func cancel(collectionId: String) {
        tasks[collectionId]?.cancel()
        tasks[collectionId] = nil
        collectionStates[collectionId] = .none
    }

    func remove(collectionId: String) {
        cancel(collectionId: collectionId)
        guard let collection = collections.first(where: { $0.id == collectionId }) else { return }

        // Un brano presente anche in un'altra raccolta scaricata non va cancellato.
        let others = collections.filter { $0.id != collectionId }
        let stillNeeded = Set(others.flatMap(\.songIds))

        for songId in collection.songIds where !stillNeeded.contains(songId) {
            if let url = localURL(for: songId) {
                try? FileManager.default.removeItem(at: url)
            }
            if let cover = songs[songId]?.coverArt,
               let url = localArtworkURL(for: cover),
               !stillNeededCovers(excluding: collectionId).contains(cover) {
                try? FileManager.default.removeItem(at: url)
            }
            songs[songId] = nil
        }

        removeRecord(collectionId)
        collectionStates[collectionId] = .none
        saveIndex()
        recomputeUsedBytes()
    }

    func removeAll() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        try? FileManager.default.removeItem(at: root)
        for directory in [root, audioDirectory, artworkDirectory] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        songs.removeAll()
        collections.removeAll()
        collectionStates.removeAll()
        usedBytes = 0
    }

    /// Riallinea lo stato di una raccolta con quello che c'è davvero su disco.
    func restoreState(forCollection id: String, songs tracks: [Song]) {
        guard !tracks.isEmpty, tasks[id] == nil else { return }
        let complete = tracks.allSatisfy { songs[$0.id] != nil }
        collectionStates[id] = complete ? .completed : .none
    }

    // MARK: Scaricamento

    private func downloadSong(_ song: Song) async {
        guard songs[song.id] == nil,
              let client,
              let source = client.streamURL(for: song.id, quality: quality)
        else { return }

        do {
            let (temporary, response) = try await URLSession.shared.download(from: source)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                try? FileManager.default.removeItem(at: temporary)
                return
            }

            // L'estensione conta: senza, il lettore non riconosce il formato del file.
            let ext = Self.fileExtension(for: song, quality: quality, response: http)
            let destination = audioDirectory.appendingPathComponent("\(song.id).\(ext)")
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)

            songs[song.id] = song
            await downloadArtwork(song.coverArt)
        } catch {
            // Un brano non scaricato non deve interrompere il resto della raccolta.
        }
    }

    private func downloadArtwork(_ coverArt: String?) async {
        guard let coverArt, !coverArt.isEmpty,
              localArtworkURL(for: coverArt) == nil,
              let client,
              let url = client.coverArtURL(coverArt, size: 640)
        else { return }

        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              http.mimeType?.hasPrefix("image") == true
        else { return }

        let destination = artworkDirectory.appendingPathComponent("\(Self.safeName(coverArt)).jpg")
        try? data.write(to: destination)
    }

    /// Estensione da dare al file salvato: quella del tipo restituito dal server,
    /// altrimenti quella derivata dalla qualità richiesta.
    private static func fileExtension(
        for song: Song,
        quality: AudioQuality,
        response: HTTPURLResponse
    ) -> String {
        if let mime = response.mimeType {
            switch mime {
            case "audio/mpeg": return "mp3"
            case "audio/flac", "audio/x-flac": return "flac"
            case "audio/mp4", "audio/x-m4a": return "m4a"
            case "audio/aac": return "aac"
            case "audio/ogg": return "ogg"
            case "audio/wav", "audio/x-wav": return "wav"
            default: break
            }
        }
        if quality.maxBitRate != nil { return "mp3" }
        let suffix = (song.suffix ?? "").lowercased()
        return knownExtensions.contains(suffix) ? suffix : "mp3"
    }

    // MARK: Indice su disco

    private struct Index: Codable {
        var songs: [String: Song]
        var collections: [DownloadedCollection]
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let index = try? JSONDecoder().decode(Index.self, from: data)
        else { return }

        // Si tengono solo i brani il cui file esiste davvero.
        songs = index.songs.filter { localURL(for: $0.key) != nil }
        collections = index.collections.compactMap { collection in
            var updated = collection
            updated.songIds = collection.songIds.filter { songs[$0] != nil }
            return updated.songIds.isEmpty ? nil : updated
        }
        for collection in collections {
            collectionStates[collection.id] = .completed
        }
    }

    private func saveIndex() {
        let index = Index(songs: songs, collections: collections)
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    private func upsert(_ collection: DownloadedCollection) {
        if let position = collections.firstIndex(where: { $0.id == collection.id }) {
            collections[position] = collection
        } else {
            collections.insert(collection, at: 0)
        }
    }

    private func removeRecord(_ id: String) {
        collections.removeAll { $0.id == id }
    }

    private func stillNeededCovers(excluding collectionId: String) -> Set<String> {
        let others = collections.filter { $0.id != collectionId }
        var covers = Set(others.compactMap(\.coverArt))
        for songId in others.flatMap(\.songIds) {
            if let cover = songs[songId]?.coverArt { covers.insert(cover) }
        }
        return covers
    }

    private func recomputeUsedBytes() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: audioDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []
        let art = (try? FileManager.default.contentsOfDirectory(
            at: artworkDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []
        usedBytes = (files + art).reduce(into: Int64(0)) { total, url in
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Gli identificativi di copertina contengono caratteri non adatti a un nome file.
    private static func safeName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
    }

    var usedSpaceText: String {
        ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
    }
}

/// Pulsante di scaricamento con i tre stati dell'originale:
/// freccia vuota, anello di avanzamento, freccia piena d'accento.
struct DownloadButton: View {

    let state: DownloadState
    var size: CGFloat = 24
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.impact()
            action()
        } label: {
            ZStack {
                switch state {
                case .none:
                    Image(systemName: "arrow.down.circle")
                        .font(Typography.system(size))
                        .foregroundStyle(Theme.Color.textSecondary)
                case .inProgress(let fraction):
                    ZStack {
                        Circle()
                            .stroke(Theme.Color.textSecondary.opacity(0.35), lineWidth: 2)
                        Circle()
                            .trim(from: 0, to: max(0.02, fraction))
                            .stroke(Theme.Color.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Rectangle()
                            .fill(Theme.Color.accent)
                            .frame(width: size * 0.28, height: size * 0.28)
                    }
                    .frame(width: size, height: size)
                    .animation(.easeOut(duration: 0.25), value: fraction)
                case .completed:
                    Image(systemName: "arrow.down.circle.fill")
                        .font(Typography.system(size))
                        .foregroundStyle(Theme.Color.accent)
                }
            }
            .frame(width: size + 4, height: size + 4)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        switch state {
        case .none: return "Scarica"
        case .inProgress: return "Scaricamento in corso, tocca per annullare"
        case .completed: return "Scaricato, tocca per rimuovere"
        }
    }
}
