import Foundation
import SwiftUI

/// Stato di scaricamento di una raccolta (album, playlist, preferiti).
enum DownloadState: Equatable {
    case none
    /// Frazione completata, da 0 a 1.
    case inProgress(Double)
    /// Chiesta ma non finita, e non in corso: app chiusa a metà, brani non riusciti,
    /// dati mobili senza permesso.
    case partial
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
    /// Falso coi dati mobili se i download sono solo via Wi-Fi (Impostazioni).
    var mayDownload: () -> Bool = { true }
    /// Vero quando il server non risponde (`Connectivity`): niente riprese a vuoto.
    var isOffline: () -> Bool = { false }
    /// Brani chiesti e non ancora sul telefono, per riprendere.
    private var wanted: [String: Song] = [:]
    /// "I download ripartono con il Wi-Fi" si dice una volta sola.
    private var waitingToast = false

    /// Da 0 a 1: quanto di una raccolta è già sul telefono.
    func fraction(forCollection id: String) -> Double {
        guard let ids = collections.first(where: { $0.id == id })?.songIds, !ids.isEmpty else { return 0 }
        return Double(ids.filter { songs[$0] != nil }.count) / Double(ids.count)
    }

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

    /// Il tasto: scarica, toglie mentre scarica o a download finito, riprende se è a metà.
    func toggle(_ collection: DownloadedCollection, songs tracks: [Song]) {
        switch state(forCollection: collection.id) {
        case .completed, .inProgress:
            remove(collectionId: collection.id)
        case .partial:
            sync(collection.id, songs: tracks.isEmpty ? wantedSongs(collection.id) : tracks)
        case .none:
            download(collection, songs: tracks)
        }
    }

    func download(_ collection: DownloadedCollection, songs tracks: [Song]) {
        guard !tracks.isEmpty, tasks[collection.id] == nil else { return }
        upsert(collection)
        sync(collection.id, songs: tracks)
    }

    /// I brani chiesti per una raccolta, anche quelli non ancora sul telefono.
    private func wantedSongs(_ id: String) -> [Song] {
        collections.first { $0.id == id }?.songIds.compactMap { songs[$0] ?? wanted[$0] } ?? []
    }

    /// Porta una raccolta scaricata ad avere questi brani: scarica i nuovi, toglie quelli
    /// usciti. Playlist e "Brani che ti piacciono" si risincronizzano così, e così riprende
    /// un download rimasto a metà.
    private func sync(_ id: String, songs tracks: [Song]) {
        guard !tracks.isEmpty, tasks[id] == nil, let position = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[position].songIds = tracks.map(\.id)
        for track in tracks where songs[track.id] == nil { wanted[track.id] = track }
        let record = collections[position]
        let missing = tracks.filter { songs[$0.id] == nil }
        cleanup()
        guard !missing.isEmpty else {
            collectionStates[id] = .completed
            return saveIndex()
        }
        // coi dati mobili senza permesso: resta a metà, `resumeDownloads` riparte col Wi-Fi
        guard mayDownload() else {
            collectionStates[id] = .partial
            saveIndex()
            if !waitingToast { toast(t("I download ripartono con il Wi-Fi")) }
            waitingToast = true
            return
        }
        if missing.count == tracks.count { toast(t("Download di %@ iniziato", record.title)) }
        collectionStates[id] = .inProgress(Double(tracks.count - missing.count) / Double(tracks.count))
        saveIndex()

        tasks[id] = Task {
            var done = tracks.count - missing.count
            for track in missing {
                if Task.isCancelled { return }
                guard mayDownload() else { break }
                await downloadSong(track)
                if Task.isCancelled { return }
                done += 1
                collectionStates[id] = .inProgress(Double(done) / Double(tracks.count))
                // L'indice viene salvato a ogni brano: se l'app viene chiusa a metà
                // scaricamento, quello che è già su disco resta e alla riapertura si riprende.
                saveIndex()
            }
            // La copertina della raccolta viene salvata a parte: senza rete
            // serve anche quando i brani hanno copertine proprie.
            await downloadArtwork(record.coverArt)
            if Task.isCancelled { return }

            tasks[id] = nil
            let failed = tracks.filter { songs[$0.id] == nil }.count
            collectionStates[id] = failed == 0 ? .completed : .partial
            if failed == 0 {
                Haptics.success()
                toast(t("%@ scaricato", record.title))
            } else if !mayDownload() {
                toast(t("I download ripartono con il Wi-Fi"))
                waitingToast = true
            } else {
                Haptics.warning()
                toast(t("%lld brani non sono stati scaricati: tocca di nuovo il tasto per riprovare", failed))
            }
            saveIndex()
            recomputeUsedBytes()
        }
    }

    /// Di nuovo col Wi-Fi (o permesso coi dati mobili), o app riaperta: i download rimasti
    /// a metà vanno avanti.
    func resumeDownloads() {
        guard client != nil, !isOffline(), mayDownload() else { return }
        waitingToast = false
        for collection in collections where state(forCollection: collection.id) == .partial {
            sync(collection.id, songs: wantedSongs(collection.id))
        }
    }

    /// La raccolta com'è adesso sul server: se è scaricata, la si riallinea.
    func resync(collectionId id: String, songs tracks: [Song]) {
        guard let record = collections.first(where: { $0.id == id }) else { return }
        if record.songIds != tracks.map(\.id) || state(forCollection: id) == .partial { sync(id, songs: tracks) }
    }

    func remove(collectionId: String) {
        tasks[collectionId]?.cancel()
        tasks[collectionId] = nil
        removeRecord(collectionId)
        collectionStates[collectionId] = nil
        cleanup()
        saveIndex()
        recomputeUsedBytes()
    }

    /// Toglie dal telefono i file che nessuna raccolta usa più.
    private func cleanup() {
        let used = Set(collections.flatMap(\.songIds))
        let covers = stillNeededCovers()
        for (songId, song) in songs where !used.contains(songId) {
            if let url = localURL(for: songId) { try? FileManager.default.removeItem(at: url) }
            if let cover = song.coverArt, !covers.contains(cover), let url = localArtworkURL(for: cover) {
                try? FileManager.default.removeItem(at: url)
            }
            songs[songId] = nil
        }
        wanted = wanted.filter { used.contains($0.key) && songs[$0.key] == nil }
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
        wanted.removeAll()
        usedBytes = 0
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
            // tolta nel frattempo: il file non deve restare senza raccolta
            guard !Task.isCancelled else { return try FileManager.default.removeItem(at: temporary) }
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
    static func fileExtension(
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
        var wanted: [String: Song]? = nil
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let index = try? JSONDecoder().decode(Index.self, from: data)
        else { return }

        // Si tengono solo i brani il cui file esiste davvero.
        songs = index.songs.filter { localURL(for: $0.key) != nil }
        wanted = (index.wanted ?? [:]).filter { songs[$0.key] == nil }
        // una raccolta rimasta a metà resta, con tutti i suoi brani: si riprende
        collections = index.collections
        for collection in collections {
            let complete = collection.songIds.allSatisfy { songs[$0] != nil }
            collectionStates[collection.id] = complete ? .completed : .partial
        }
    }

    private func saveIndex() {
        let index = Index(songs: songs, collections: collections, wanted: wanted)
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

    private func stillNeededCovers() -> Set<String> {
        var covers = Set(collections.compactMap(\.coverArt))
        for songId in collections.flatMap(\.songIds) {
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
                case .none, .partial:
                    Image(systemName: state == .partial ? "arrow.down.circle.dotted" : "arrow.down.circle")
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
        case .partial: return "Riprendi download"
        case .inProgress: return "Scaricamento in corso, tocca per annullare"
        case .completed: return "Scaricato, tocca per rimuovere"
        }
    }
}
