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

/// Gestisce le copie locali dei brani, per l'ascolto senza rete.
/// I file finiscono in Application Support, esclusi dal backup di iCloud.
@MainActor
final class DownloadManager: ObservableObject {

    /// Brani presenti su disco.
    @Published private(set) var downloadedSongIds: Set<String> = []
    /// Avanzamento per raccolta, indicizzato dal suo identificativo.
    @Published private(set) var collectionStates: [String: DownloadState] = [:]
    @Published private(set) var usedBytes: Int64 = 0

    var client: SubsonicClient?
    var quality: AudioQuality = .high

    private let directory: URL
    private var tasks: [String: Task<Void, Never>] = [:]

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var mutableDirectory = directory
        try? mutableDirectory.setResourceValues(resourceValues)

        reloadIndex()
    }

    // MARK: Interrogazioni

    func isDownloaded(_ song: Song) -> Bool { downloadedSongIds.contains(song.id) }

    func state(forCollection id: String) -> DownloadState {
        collectionStates[id] ?? .none
    }

    /// File locale da riprodurre al posto dello streaming, quando esiste.
    func localURL(for songId: String) -> URL? {
        let url = fileURL(for: songId)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Comandi

    /// Avvia o annulla lo scaricamento di una raccolta.
    func toggle(collectionId: String, songs: [Song]) {
        switch state(forCollection: collectionId) {
        case .completed:
            remove(collectionId: collectionId, songs: songs)
        case .inProgress:
            cancel(collectionId: collectionId)
        case .none:
            download(collectionId: collectionId, songs: songs)
        }
    }

    func download(collectionId: String, songs: [Song]) {
        guard !songs.isEmpty, tasks[collectionId] == nil else { return }
        collectionStates[collectionId] = .inProgress(0)

        tasks[collectionId] = Task {
            var completed = 0
            for song in songs {
                if Task.isCancelled { break }
                await downloadSong(song)
                completed += 1
                collectionStates[collectionId] = .inProgress(Double(completed) / Double(songs.count))
            }

            tasks[collectionId] = nil
            if Task.isCancelled {
                collectionStates[collectionId] = .none
            } else {
                let allPresent = songs.allSatisfy { downloadedSongIds.contains($0.id) }
                collectionStates[collectionId] = allPresent ? .completed : .none
            }
            recomputeUsedBytes()
        }
    }

    func cancel(collectionId: String) {
        tasks[collectionId]?.cancel()
        tasks[collectionId] = nil
        collectionStates[collectionId] = .none
    }

    func remove(collectionId: String, songs: [Song]) {
        cancel(collectionId: collectionId)
        for song in songs {
            try? FileManager.default.removeItem(at: fileURL(for: song.id))
            downloadedSongIds.remove(song.id)
        }
        collectionStates[collectionId] = .none
        recomputeUsedBytes()
    }

    /// Cancella ogni copia locale.
    func removeAll() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        downloadedSongIds.removeAll()
        collectionStates.removeAll()
        usedBytes = 0
    }

    /// Ricalcola lo stato delle raccolte già scaricate all'avvio.
    func restoreState(forCollection id: String, songs: [Song]) {
        guard !songs.isEmpty, tasks[id] == nil else { return }
        let allPresent = songs.allSatisfy { downloadedSongIds.contains($0.id) }
        collectionStates[id] = allPresent ? .completed : .none
    }

    // MARK: Interno

    private func downloadSong(_ song: Song) async {
        guard !downloadedSongIds.contains(song.id),
              let client,
              let source = client.streamURL(for: song.id, quality: quality)
        else { return }

        do {
            let (temporary, response) = try await URLSession.shared.download(from: source)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                try? FileManager.default.removeItem(at: temporary)
                return
            }
            let destination = fileURL(for: song.id)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
            downloadedSongIds.insert(song.id)
        } catch {
            // Un brano non scaricato non deve interrompere il resto della raccolta.
        }
    }

    private func fileURL(for songId: String) -> URL {
        // L'estensione non conta per la riproduzione: il contenuto è quello richiesto al server.
        directory.appendingPathComponent("\(songId).audio")
    }

    private func reloadIndex() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []

        downloadedSongIds = Set(files.map { $0.deletingPathExtension().lastPathComponent })
        usedBytes = files.reduce(into: Int64(0)) { total, url in
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    private func recomputeUsedBytes() {
        reloadIndex()
    }

    var usedSpaceText: String {
        ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
    }
}

/// Pulsante di scaricamento con i tre stati dell'originale:
/// freccia vuota, anello di avanzamento, spunta verde.
struct DownloadButton: View {

    let state: DownloadState
    var size: CGFloat = 24
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                switch state {
                case .none:
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: size))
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
                        .font(.system(size: size))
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
