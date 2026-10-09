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

    /// La coda con le regole della webapp (`PlayQueue`).
    @Published private(set) var q = PlayQueue() { didSet { syncPreload() } }
    var queue: [Song] { q.list.map(\.song) }
    var currentIndex: Int { q.index }
    @Published private(set) var isPlaying: Bool = false
    /// Vero mentre il brano sta caricando e non è ancora partito.
    @Published private(set) var isBuffering: Bool = false
    @Published private(set) var context: PlaybackContext = .none

    /// Accenderlo o spegnerlo riordina la coda senza fermare il brano in corso.
    var shuffleEnabled: Bool {
        get { q.shuffle }
        set { q = q.settingShuffle(newValue) }
    }
    @Published var repeatMode: RepeatMode = .off { didSet { syncPreload() } }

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

    var currentSong: Song? { q.current?.song }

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
        repeatMode != .off || currentIndex < q.list.count - 1
    }

    // MARK: Dipendenze

    /// Iniettato dalla sessione una volta effettuato l'accesso.
    var client: SubsonicClient?
    var quality: AudioQuality = .high
    /// Restituisce il file già scaricato per un brano, quando esiste.
    var localFileResolver: ((String) -> URL?)?

    // MARK: Interno

    /// Con il brano dopo già in coda: alla fine di questo parte senza pause (gapless).
    private let player = AVQueuePlayer()
    /// La voce che suona nel lettore (può restare indietro a `q` per un istante).
    private var loadedKey: Int?
    /// L'elemento del lettore che suona la voce `loadedKey`.
    private weak var playingItem: AVPlayerItem?
    /// Il brano dopo, già nella coda del lettore.
    private var preloaded: (key: Int, item: AVPlayerItem)?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    /// Cresce a ogni salto nel brano: Connect lo dice agli altri dispositivi.
    @Published private(set) var seeks = 0
    /// Cresce ogni volta che l'audio parte qui: per Connect la musica è di questo dispositivo.
    @Published private(set) var starts = 0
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
        self.context = context
        q = .start(songs, at: index, shuffle: q.shuffle)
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
        self.context = context
        q = .startShuffled(songs)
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

    /// Il pulsante avanti ignora il repeat-one e passa comunque al brano dopo.
    func next() {
        advance(by: 1, repeat: repeatMode == .one ? .all : repeatMode)
    }

    /// Torna indietro solo se sono passati meno di 3 secondi, altrimenti riparte da capo.
    func previous() {
        if elapsed > 3 {
            seek(to: 0)
            return
        }
        advance(by: -1, repeat: repeatMode)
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
        syncPreload()

        guard let option else { return }

        switch option {
        case .endOfTrack:
            stopsAtEndOfTrack = true
            syncPreload()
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

    /// "Riproduci dopo": in testa alla coda manuale.
    func playNext(_ songs: [Song]) { enqueue(songs, .next) }

    /// "Aggiungi alla coda": in fondo alla coda manuale, ma sempre prima
    /// dei brani della sorgente.
    func addToQueue(_ songs: [Song]) { enqueue(songs, .last) }

    private func enqueue(_ songs: [Song], _ position: PlayQueue.Where) {
        guard !songs.isEmpty else { return }
        let wasEmpty = q.list.isEmpty
        q = q.enqueuing(songs, position)
        // Nessuna sorgente: la coda manuale è tutto ciò che c'è.
        if wasEmpty { loadCurrent(autoplay: true) }
    }

    /// Quanti brani, subito dopo quello in corso, vengono dalla coda manuale.
    var manualCount: Int { q.upcoming.filter(\.isManual).count }

    func remove(key: Int) {
        q = q.removing(key)
    }

    /// Sposta una voce in arrivo: `from` e `to` contano da quella dopo il brano in corso,
    /// e `to` è la posizione dopo averla tolta.
    func moveUpcoming(from: Int, to: Int) {
        q = q.moving(from: from, to: to)
    }

    /// Salta direttamente a un brano della coda (tap su una riga della schermata Coda).
    func jump(to index: Int) {
        guard q.list.indices.contains(index) else { return }
        q.index = index
        loadCurrent(autoplay: true)
    }

    func clearQueueAfterCurrent() {
        q = q.clearingUpcoming()
    }

    // MARK: - Interno: caricamento

    private func advance(by delta: Int, repeat mode: RepeatMode) {
        guard !q.list.isEmpty else { return }
        guard let target = q.step(delta, repeat: mode) else {
            // Fine della coda: si ferma sull'ultimo brano.
            pause()
            seek(to: 0)
            return
        }
        q.index = target
        loadCurrent(autoplay: true)
    }

    /// Se il brano è stato scaricato si legge da disco, altrimenti si trasmette dal server.
    private func makeItem(_ song: Song) -> AVPlayerItem? {
        guard let url = localFileResolver?(song.id) ?? client?.streamURL(for: song.id, quality: quality) else { return nil }
        let item = AVPlayerItem(url: url)
        // Un margine ampio di riempimento riduce gli stalli, che sullo streaming
        // trascodificato fanno ripartire il brano da capo.
        item.preferredForwardBufferDuration = 30
        return item
    }

    private func loadCurrent(autoplay: Bool, startAt seconds: Double = 0) {
        guard let entry = q.current, let item = makeItem(entry.song) else { return }
        player.removeAllItems()
        preloaded = nil
        player.insert(item, after: nil)
        begin(entry, item: item, startAt: seconds)
        if autoplay {
            player.play()
            isPlaying = true
            starts += 1
        }
        announce(entry.song, autoplay: autoplay)
    }

    /// Il brano dopo, nella coda del lettore subito dietro quello in corso. Niente con
    /// "ripeti uno" o il timer a fine brano: lì alla fine il lettore si ferma (`.pause`).
    private func syncPreload() {
        guard loadedKey == q.current?.key, let current = player.currentItem else { return }
        let wanted = repeatMode == .one || stopsAtEndOfTrack ? nil : q.step(1, repeat: repeatMode).map { q.list[$0] }
        if preloaded?.key != wanted?.key {
            if let old = preloaded { player.remove(old.item) }
            preloaded = nil
            if let wanted, let item = makeItem(wanted.song) {
                player.insert(item, after: current)
                preloaded = (wanted.key, item)
            }
        }
        player.actionAtItemEnd = preloaded == nil ? .pause : .advance
    }

    /// Il lettore è passato da solo al brano già in coda.
    private func adoptPreloaded() -> Bool {
        guard let next = preloaded, player.currentItem === next.item,
              let index = q.list.firstIndex(where: { $0.key == next.key })
        else { return false }
        preloaded = nil
        loadedKey = next.key
        q.index = index
        begin(q.list[index], item: next.item, startAt: 0)
        announce(q.list[index].song, autoplay: true)
        return true
    }

    /// Un brano nuovo nel lettore: stato, durata e osservazione.
    private func begin(_ entry: PlayQueue.Entry, item: AVPlayerItem, startAt seconds: Double) {
        loadedKey = entry.key
        playingItem = item
        scrobbledSongId = nil
        isBuffering = true
        elapsed = seconds
        duration = Double(entry.song.duration ?? 0)

        var hasSeeked = false
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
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

        syncPreload()
    }

    /// Schermata di blocco, server, recenti e sessione salvata per il brano appena partito.
    private func announce(_ song: Song, autoplay: Bool) {
        updateNowPlayingInfo()
        if !isRestoring {
            notifyServerPlaybackStarted(song)
            if autoplay, !Self.isTesting { RecentsStore.shared.record(song, context: context) }
        }
        saveState()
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
        ) { [weak self] note in
            Task { @MainActor in
                // solo il brano in corso: uno tolto dalla coda del lettore non conta
                guard let self, (note.object as? AVPlayerItem) === self.playingItem else { return }
                if self.stopsAtEndOfTrack {
                    self.pause()
                    self.seek(to: 0)
                    self.setSleepTimer(nil)
                    return
                }
                if self.repeatMode == .one {
                    self.seek(to: 0)
                    self.player.play()
                } else if !self.adoptPreloaded() {
                    self.advance(by: 1, repeat: self.repeatMode)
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
        var q: PlayQueue?
        /// Sessioni di prima di `PlayQueue`: solo la lista dei brani.
        var queue: [Song]? = nil
        var index: Int? = nil
        var elapsed: Double
        var context: PlaybackContext
        var repeatMode: Int

        var playQueue: PlayQueue? {
            if let q { return q }
            guard let queue else { return nil }
            return .start(queue, at: index ?? 0, shuffle: false)
        }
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
        guard q.current != nil else { return }
        if !force, Date().timeIntervalSince(lastSaved) < 4 { return }
        lastSaved = Date()

        let session = SavedSession(q: q, elapsed: elapsed, context: context, repeatMode: repeatMode.rawValue)
        guard let data = try? JSONEncoder().encode(session) else { return }
        UserDefaults.standard.set(data, forKey: Self.sessionKey)
    }

    /// Riprende la sessione precedente senza far partire l'audio: la barra in
    /// basso riappare esattamente dov'era, e basta un tocco per continuare.
    func restoreState() {
        guard q.list.isEmpty,
              let data = UserDefaults.standard.data(forKey: Self.sessionKey),
              let session = try? JSONDecoder().decode(SavedSession.self, from: data),
              var restored = session.playQueue,
              restored.current != nil
        else { return }

        isRestoring = true
        defer { isRestoring = false }

        // chiavi nuove, le stesse in lista e sorgente: le salvate si scontrerebbero con le prossime
        var keys: [Int: Int] = [:]
        let renew = { (e: PlayQueue.Entry) -> PlayQueue.Entry in
            var r = e
            if let key = keys[e.key] { r.key = key } else { r = PlayQueue.renew(e); keys[e.key] = r.key }
            return r
        }
        restored.list = restored.list.map(renew)
        restored.source = restored.source.map(renew)
        q = restored
        context = session.context
        repeatMode = RepeatMode(rawValue: session.repeatMode) ?? .off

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
