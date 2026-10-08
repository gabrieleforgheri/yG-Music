import AVFoundation
import Combine
import MediaPlayer
import SwiftUI

/// Modalità di ripetizione, nell'ordine in cui ruota il pulsante.
enum RepeatMode: Int, CaseIterable {
    case off, all, one

    var next: RepeatMode {
        RepeatMode(rawValue: (rawValue + 1) % RepeatMode.allCases.count) ?? .off
    }
}

/// Durata scelta per il timer di spegnimento.
enum SleepTimerOption: Identifiable, Hashable {
    case minutes(Int)
    /// Si ferma quando finisce il brano in corso.
    case endOfTrack

    var id: String {
        switch self {
        case .minutes(let value): return "m\(value)"
        case .endOfTrack: return "track"
        }
    }

    var title: String {
        switch self {
        case .minutes(let value) where value >= 60:
            let hours = value / 60
            return tCount(hours, one: "1 ora", many: "%lld ore")
        case .minutes(let value): return t("%lld minuti", value)
        case .endOfTrack: return t("Fine del brano")
        }
    }

    static let all: [SleepTimerOption] = [
        .minutes(5), .minutes(10), .minutes(15), .minutes(30),
        .minutes(45), .minutes(60), .endOfTrack
    ]
}

/// Da dove è partita la riproduzione: alimenta la riga "In riproduzione da…" del Now Playing.
struct PlaybackContext: Equatable, Codable {
    enum Kind: Equatable, Codable { case album, playlist, artist, search, radio, mix, liked, queue }

    var kind: Kind
    var title: String
    /// Identificativo della sorgente, quando esiste (per aprire la pagina dal Now Playing).
    var id: String?

    static let none = PlaybackContext(kind: .queue, title: "In riproduzione", id: nil)
}

/// Motore audio: coda, stato di riproduzione, integrazione con schermata di blocco e Control Center.
@MainActor
final class PlayerEngine: ObservableObject {

    // MARK: Stato pubblicato

    @Published private(set) var queue: [Song] = []
    @Published private(set) var currentIndex: Int = 0
    @Published private(set) var isPlaying: Bool = false
    /// Vero mentre il brano sta caricando e non è ancora partito.
    @Published private(set) var isBuffering: Bool = false
    @Published private(set) var context: PlaybackContext = .none

    @Published var shuffleEnabled: Bool = false { didSet { rebuildOrderForShuffle(wasEnabled: oldValue) } }

    /// Imposta la modalità casuale senza toccare l'ordine della coda.
    private var storedShuffle: Bool {
        get { shuffleEnabled }
        set {
            guard newValue != shuffleEnabled else { return }
            isRestoring = true
            shuffleEnabled = newValue
            isRestoring = false
        }
    }
    @Published var repeatMode: RepeatMode = .off

    /// Timer di spegnimento attivo, se impostato.
    @Published private(set) var sleepTimer: SleepTimerOption?
    /// Istante in cui la riproduzione si fermerà, per il conto alla rovescia.
    @Published private(set) var sleepTimerFiresAt: Date?

    /// Posizione corrente in secondi. Aggiornata ~4 volte al secondo.
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    /// Mentre l'utente trascina la barra, l'aggiornamento automatico è sospeso.
    @Published var isScrubbing: Bool = false
    /// Vero mentre un salto è in corso: il tempo osservato va ignorato.
    private var isSeeking = false

    var currentSong: Song? {
        queue.indices.contains(currentIndex) ? queue[currentIndex] : nil
    }

    /// Vero quando c'è qualcosa da mostrare nella mini player.
    var hasActiveTrack: Bool { currentSong != nil }

    /// Vero mentre si sta riprendendo una sessione precedente: evita che il
    /// ripristino venga scambiato per un ascolto e finisca nello storico.
    private var isRestoring = false

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(elapsed / duration, 0), 1)
    }

    var canSkipForward: Bool {
        repeatMode != .off || currentIndex < queue.count - 1
    }

    // MARK: Dipendenze

    /// Iniettato dalla sessione una volta effettuato l'accesso.
    var client: SubsonicClient?
    var quality: AudioQuality = .high
    /// Restituisce il file già scaricato per un brano, quando esiste.
    var localFileResolver: ((String) -> URL?)?

    // MARK: Interno

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    /// Ordine originale della coda, conservato per poter disattivare lo shuffle.
    private var unshuffledQueue: [Song] = []
    /// Brani messi in coda a mano dall'utente, in ordine di aggiunta.
    /// Nell'originale vengono sempre prima del resto della sorgente, anche
    /// quando la riproduzione casuale rimescola tutto il resto.
    @Published private(set) var manualQueue: [Song] = []
    /// Cresce a ogni salto nel brano: Connect lo dice agli altri dispositivi.
    @Published private(set) var seeks = 0
    /// Cresce ogni volta che l'audio parte qui: per Connect la musica è di questo dispositivo.
    @Published private(set) var starts = 0
    /// La sorgente nell'ordine originale, per la sessione di Connect.
    var sourceOrder: [Song] { unshuffledQueue }
    var volume: Float {
        get { player.volume }
        set { player.volume = max(0, min(1, newValue)) }
    }
    /// Evita di inviare due volte lo scrobble per lo stesso brano.
    private var scrobbledSongId: String?
    private var sleepTask: Task<Void, Never>?
    /// Vero quando il timer deve fermare tutto alla fine del brano in corso.
    private var stopsAtEndOfTrack = false

    init() {
        configureAudioSession()
        configureRemoteCommands()
        observePlayer()
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    // MARK: - Avvio riproduzione

    /// Sostituisce la coda e parte dal brano indicato.
    func play(songs: [Song], startAt index: Int = 0, context: PlaybackContext) {
        guard !songs.isEmpty else { return }
        let safeIndex = min(max(index, 0), songs.count - 1)

        // Avviare una nuova sorgente svuota quel che era in attesa.
        manualQueue = []
        unshuffledQueue = songs
        self.context = context

        if shuffleEnabled {
            // Il brano scelto resta primo, il resto viene mescolato dietro.
            let chosen = songs[safeIndex]
            var rest = songs
            rest.remove(at: safeIndex)
            queue = [chosen] + rest.shuffled()
            currentIndex = 0
        } else {
            queue = songs
            currentIndex = safeIndex
        }

        loadCurrent(autoplay: true)
    }

    /// Accende o spegne la riproduzione casuale senza toccare la riproduzione:
    /// premere il comando riordina la coda, non avvia un brano.
    func toggleShuffle() {
        shuffleEnabled.toggle()
    }

    /// Avvia una coda mescolata (pulsante shuffle grande delle intestazioni).
    func playShuffled(songs: [Song], context: PlaybackContext) {
        guard !songs.isEmpty else { return }
        manualQueue = []
        shuffleEnabled = true
        unshuffledQueue = songs
        self.context = context
        queue = songs.shuffled()
        currentIndex = 0
        loadCurrent(autoplay: true)
    }

    // MARK: - Comandi di trasporto

    func togglePlayPause() {
        guard hasActiveTrack else { return }
        isPlaying ? pause() : resume()
    }

    func resume() {
        guard hasActiveTrack else { return }
        player.play()
        isPlaying = true
        starts += 1
        updateNowPlayingPlaybackState()
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlayingPlaybackState()
        saveState()
    }

    func next() {
        if repeatMode == .one {
            // Il pulsante avanti ignora il repeat-one e passa comunque al brano dopo.
            advance(by: 1, wrap: true, autoplay: true)
        } else {
            advance(by: 1, wrap: repeatMode == .all, autoplay: true)
        }
    }

    /// Torna indietro solo se sono passati meno di 3 secondi, altrimenti riparte da capo.
    func previous() {
        if elapsed > 3 {
            seek(to: 0)
            return
        }
        advance(by: -1, wrap: repeatMode == .all, autoplay: true)
    }

    func seek(to seconds: Double) {
        let target = max(0, seconds)
        // La posizione mostrata si sposta subito, e il tempo osservato viene
        // ignorato finché il salto non è concluso: senza questo la barra
        // tornava indietro per un istante a ogni spostamento.
        elapsed = target
        isSeeking = true
        seeks += 1

        let time = CMTime(seconds: target, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in
                guard let self else { return }
                if finished { self.elapsed = target }
                self.isSeeking = false
                self.updateNowPlayingPlaybackState()
                self.saveState(force: true)
            }
        }
    }

    func seek(toFraction fraction: Double) {
        guard duration > 0 else { return }
        seek(to: duration * fraction)
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
    }

    // MARK: - Timer di spegnimento

    func setSleepTimer(_ option: SleepTimerOption?) {
        sleepTask?.cancel()
        sleepTask = nil
        stopsAtEndOfTrack = false
        sleepTimer = option
        sleepTimerFiresAt = nil

        guard let option else { return }

        switch option {
        case .endOfTrack:
            stopsAtEndOfTrack = true
        case .minutes(let value):
            let deadline = Date().addingTimeInterval(TimeInterval(value * 60))
            sleepTimerFiresAt = deadline
            sleepTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Double(value * 60)))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.pause()
                    self?.setSleepTimer(nil)
                }
            }
        }
    }

    // MARK: - Modifica della coda

    /// Inserisce subito dopo il brano corrente ("Aggiungi alla coda" mette in fondo,
    /// "Riproduci dopo" subito dopo).
    /// "Riproduci dopo": in testa alla coda manuale.
    func playNext(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        manualQueue.insert(contentsOf: songs, at: 0)
        rebuildQueueAroundCurrent()
    }

    /// "Aggiungi alla coda": in fondo alla coda manuale, ma sempre prima
    /// dei brani della sorgente.
    func addToQueue(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        manualQueue.append(contentsOf: songs)
        rebuildQueueAroundCurrent()
    }

    /// Quanti brani, subito dopo quello in corso, vengono dalla coda manuale.
    var manualCount: Int { manualQueue.count }

    /// Ricompone la coda: brano in corso, poi i brani manuali, poi il resto
    /// della sorgente nell'ordine attuale (mescolato o no).
    private func rebuildQueueAroundCurrent() {
        guard queue.indices.contains(currentIndex) else {
            // Nessuna sorgente: la coda manuale è tutto ciò che c'è.
            queue = manualQueue
            unshuffledQueue = manualQueue
            currentIndex = 0
            if !manualQueue.isEmpty, player.currentItem == nil { loadCurrent(autoplay: true) }
            return
        }

        let current = queue[currentIndex]
        // I brani della sorgente ancora da suonare, escludendo quelli manuali già inseriti.
        let manualIds = Set(manualQueue.map(\.id))
        let upcomingSource = queue[(currentIndex + 1)...].filter { !manualIds.contains($0.id) }
        let played = Array(queue[..<currentIndex])

        queue = played + [current] + manualQueue + Array(upcomingSource)
        // La coda manuale non partecipa al rimescolamento: si toglie dalla copia
        // non mescolata e si rimette davanti quando serve.
        unshuffledQueue = unshuffledQueue.filter { !manualIds.contains($0.id) }
    }

    func removeFromQueue(at offsets: IndexSet) {
        // Non si rimuove il brano in riproduzione: la coda mostrata parte da quello successivo.
        let removable = offsets.filter { $0 != currentIndex }
        for index in removable.sorted(by: >) where queue.indices.contains(index) {
            let removed = queue.remove(at: index)
            manualQueue.removeAll { $0.id == removed.id }
            if index < currentIndex { currentIndex -= 1 }
        }
        unshuffledQueue = queue.filter { song in !manualQueue.contains { $0.id == song.id } }
    }

    func moveInQueue(from source: IndexSet, to destination: Int) {
        queue.move(fromOffsets: source, toOffset: destination)
        unshuffledQueue = queue
    }

    /// Salta direttamente a un brano della coda (tap su una riga della schermata Coda).
    func jump(to index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        loadCurrent(autoplay: true)
    }

    func clearQueueAfterCurrent() {
        guard queue.indices.contains(currentIndex) else { return }
        queue = Array(queue[0...currentIndex])
        unshuffledQueue = queue
    }

    // MARK: - Interno: caricamento

    private func advance(by delta: Int, wrap: Bool, autoplay: Bool) {
        guard !queue.isEmpty else { return }
        let target = currentIndex + delta

        if target < 0 {
            currentIndex = wrap ? queue.count - 1 : 0
        } else if target >= queue.count {
            guard wrap else {
                // Fine della coda: si ferma sull'ultimo brano.
                pause()
                seek(to: 0)
                return
            }
            currentIndex = 0
        } else {
            currentIndex = target
        }
        loadCurrent(autoplay: autoplay)
    }

    private func loadCurrent(autoplay: Bool, startAt seconds: Double = 0) {
        guard let song = currentSong else { return }
        // Un brano accodato a mano che parte non è più "in attesa".
        if let index = manualQueue.firstIndex(where: { $0.id == song.id }) {
            manualQueue.remove(at: index)
        }
        // Se il brano è stato scaricato si legge da disco, altrimenti si trasmette dal server.
        guard let url = localFileResolver?(song.id)
            ?? client?.streamURL(for: song.id, quality: quality)
        else { return }

        scrobbledSongId = nil
        isBuffering = true
        elapsed = 0
        duration = Double(song.duration ?? 0)

        let item = AVPlayerItem(url: url)
        // Un margine ampio di riempimento riduce gli stalli, che sullo streaming
        // trascodificato fanno ripartire il brano da capo.
        item.preferredForwardBufferDuration = 30

        var hasSeeked = false
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                if item.status == .readyToPlay {
                    self.isBuffering = false
                    let assetDuration = item.duration.seconds
                    if assetDuration.isFinite, assetDuration > 0 {
                        self.duration = assetDuration
                    }
                    // Riprendendo una sessione ci si riposiziona appena il brano
                    // è pronto, ma una volta sola: lo stato può tornare "pronto"
                    // dopo uno stallo, e un secondo salto riporterebbe indietro.
                    if seconds > 1, !hasSeeked {
                        hasSeeked = true
                        self.seek(to: seconds)
                    }
                    self.updateNowPlayingInfo()
                } else if item.status == .failed {
                    self.isBuffering = false
                    // Un brano illeggibile non deve bloccare la coda.
                    self.next()
                }
            }
        }

        player.replaceCurrentItem(with: item)
        if autoplay {
            player.play()
            isPlaying = true
            starts += 1
        }
        elapsed = seconds
        updateNowPlayingInfo()
        if !isRestoring {
            notifyServerPlaybackStarted(song)
            if autoplay, !Self.isTesting { RecentsStore.shared.record(song, context: context) }
        }
        saveState()
    }

    private func rebuildOrderForShuffle(wasEnabled: Bool) {
        // Durante il ripristino l'ordine salvato va tenuto com'è.
        guard !isRestoring, shuffleEnabled != wasEnabled, !queue.isEmpty else { return }
        let playing = currentSong

        let manualIds = Set(manualQueue.map(\.id))
        if shuffleEnabled {
            var rest = queue.filter { !manualIds.contains($0.id) }
            if let playing, let index = rest.firstIndex(of: playing) { rest.remove(at: index) }
            // Il brano in corso, poi i manuali nell'ordine scelto, poi il resto mescolato.
            queue = (playing.map { [$0] } ?? []) + manualQueue + rest.shuffled()
            currentIndex = 0
        } else {
            let source = unshuffledQueue.filter { !manualIds.contains($0.id) }
            if let playing, let index = source.firstIndex(of: playing) {
                queue = Array(source[...index]) + manualQueue + Array(source[(index + 1)...])
                currentIndex = index
            } else {
                queue = manualQueue + source
                currentIndex = 0
            }
        }
    }

    // MARK: - Osservazione del player

    private func observePlayer() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, !self.isScrubbing, !self.isSeeking else { return }
                self.elapsed = time.seconds
                self.maybeScrobble()
                if self.isPlaying { self.saveState() }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.stopsAtEndOfTrack {
                    self.pause()
                    self.seek(to: 0)
                    self.setSleepTimer(nil)
                    return
                }
                if self.repeatMode == .one {
                    self.seek(to: 0)
                    self.player.play()
                } else {
                    self.advance(by: 1, wrap: self.repeatMode == .all, autoplay: true)
                }
            }
        }
    }

    /// Metà brano ascoltato: si registra l'ascolto sul server.
    private func maybeScrobble() {
        guard let song = currentSong,
              scrobbledSongId != song.id,
              duration > 0,
              elapsed > min(duration / 2, 120)
        else { return }

        scrobbledSongId = song.id
        let client = self.client
        Task.detached { try? await client?.scrobble(songId: song.id, submission: true) }
    }

    private func notifyServerPlaybackStarted(_ song: Song) {
        let client = self.client
        Task.detached { try? await client?.scrobble(songId: song.id, submission: false) }
    }

    // MARK: - Sessione salvata

    /// Quanto basta per riaprire l'app dov'era: coda, brano, posizione e modalità.
    private struct SavedSession: Codable {
        var queue: [Song]
        var index: Int
        var elapsed: Double
        var context: PlaybackContext
        var shuffle: Bool
        var repeatMode: Int
        var manual: [Song]? = nil
    }

    private static let sessionKey = "playbackSession"
    /// Ultimo salvataggio: si scrive al più una volta ogni pochi secondi.
    private var lastSaved = Date.distantPast

    /// Registra lo stato corrente. Chiamata a ogni cambio di brano, in pausa,
    /// e mentre si ascolta a intervalli radi.
    /// Vero dentro le prove: sull'iPhone girano nell'app vera, e una coda di prova
    /// finiva nella sessione salvata e nei recenti dell'utente.
    static let isTesting = NSClassFromString("XCTestCase") != nil

    func saveState(force: Bool = false) {
        guard !Self.isTesting else { return }
        guard !queue.isEmpty, queue.indices.contains(currentIndex) else { return }
        if !force, Date().timeIntervalSince(lastSaved) < 4 { return }
        lastSaved = Date()

        let session = SavedSession(
            queue: queue,
            index: currentIndex,
            elapsed: elapsed,
            context: context,
            shuffle: shuffleEnabled,
            repeatMode: repeatMode.rawValue,
            manual: manualQueue
        )
        guard let data = try? JSONEncoder().encode(session) else { return }
        UserDefaults.standard.set(data, forKey: Self.sessionKey)
    }

    /// Riprende la sessione precedente senza far partire l'audio: la barra in
    /// basso riappare esattamente dov'era, e basta un tocco per continuare.
    func restoreState() {
        guard queue.isEmpty,
              let data = UserDefaults.standard.data(forKey: Self.sessionKey),
              let session = try? JSONDecoder().decode(SavedSession.self, from: data),
              !session.queue.isEmpty,
              session.queue.indices.contains(session.index)
        else { return }

        isRestoring = true
        defer { isRestoring = false }

        manualQueue = session.manual ?? []
        unshuffledQueue = session.queue
        queue = session.queue
        currentIndex = session.index
        context = session.context
        repeatMode = RepeatMode(rawValue: session.repeatMode) ?? .off
        // Assegnato senza passare dal `didSet`, che rimescolerebbe la coda.
        storedShuffle = session.shuffle

        duration = Double(currentSong?.duration ?? 0)
        loadCurrent(autoplay: false, startAt: session.elapsed)
    }

    func clearSavedState() {
        UserDefaults.standard.removeObject(forKey: Self.sessionKey)
    }

    // MARK: - Sessione audio

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            // Senza sessione audio la riproduzione in background non parte, ma l'app resta usabile.
        }
    }

    // MARK: - Schermata di blocco e Control Center

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let song = currentSong else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist ?? "",
            MPMediaItemPropertyAlbumTitle: song.album ?? "",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        // La copertina arriva in modo asincrono e aggiorna la voce già pubblicata.
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        guard let client, let url = client.coverArtURL(song.coverArt, size: 400) else { return }
        let songId = song.id
        Task.detached { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data)
            else { return }
            await MainActor.run {
                guard let self, self.currentSong?.id == songId else { return }
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
    }

    private func updateNowPlayingPlaybackState() {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
