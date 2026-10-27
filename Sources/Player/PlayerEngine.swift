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
    @Published private(set) var q = PlayQueue() { didSet { syncPreload(); maybeAutoplay() } }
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
    @Published var repeatMode: RepeatMode = .off { didSet { syncPreload(); maybeAutoplay() } }

    /// Timer di spegnimento attivo, se impostato.
    @Published private(set) var sleepTimer: SleepTimerOption?
    /// Istante in cui la riproduzione si fermerà, per il conto alla rovescia.
    @Published private(set) var sleepTimerFiresAt: Date?

    /// Posizione corrente in secondi. Aggiornata ~4 volte al secondo.
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    /// Mentre l'utente trascina la barra, l'aggiornamento automatico è sospeso.
    @Published var isScrubbing: Bool = false

    var currentSong: Song? { q.current?.song }

    /// Connect: la musica suona su un altro dispositivo e questo telefono ne è la copia.
    /// I comandi di qui vanno a lui (`sendRemote`, messo da `ConnectService`).
    struct Remote: Equatable {
        let id: String
        let name: String
        let kind: String
    }
    @Published private(set) var remote: Remote?
    var sendRemote: ((String, any Encodable) -> Void)?
    /// In copia il tempo avanza da sé, dall'ultimo stato ricevuto.
    private var remoteClock = (position: 0.0, at: Date(), playing: false)
    /// Quando l'audio è partito qui l'ultima volta (Connect aspetta che il server lo sappia).
    private(set) var startedAt = Date.distantPast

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
    /// Con Ruscello: Smart Shuffle e Autoplay.
    var ruscello: RuscelloClient?
    /// Autoplay: a coda finita, brani simili (Impostazioni).
    var autoplayEnabled = true { didSet { maybeAutoplay() } }
    /// Col Wi-Fi.
    var quality: AudioQuality = .high
    var cellularQuality: AudioQuality = .normal
    /// Vero coi dati mobili (`Connectivity.isExpensive`).
    var isOnCellular: () -> Bool = { false }
    /// Quanti brani della coda tenere già sul telefono (0–3), col Wi-Fi e coi dati mobili.
    /// Con 0 niente gapless: il brano dopo si scarica quando tocca a lui.
    var aheadWifi = 1 { didSet { syncPreload() } }
    var aheadCellular = 1 { didSet { syncPreload() } }
    /// I brani oltre il successivo già chiesti alla cache.
    private var warmKeys: [Int] = []
    /// Restituisce il file già scaricato per un brano, quando esiste.
    var localFileResolver: ((String) -> URL?)?
    /// Vero quando il server non risponde (`Connectivity`).
    var isOffline: () -> Bool = { false }
    /// "Mi piace" dalla schermata di blocco e da CarPlay (`LibraryStore`).
    var isLiked: (Song) -> Bool = { _ in false }
    var toggleLike: (Song) -> Void = { _ in }
    /// Brani da non suonare in questa sorgente: espliciti spenti per l'account, nascosti qui.
    var skips: (Song, PlaybackContext) -> Bool = { _, _ in false }
    /// I consigli che si stanno aggiungendo: un secondo "+" prima della risposta non li ripete.
    private var addingSuggestions = Set<String>()

    // MARK: Interno

    /// Salti esatti e brani attaccati (gapless): legge file interi su disco.
    private let audio = GaplessPlayer()
    private let cache = AudioCache.shared
    /// Il brano non ancora sul telefono parte subito in streaming da qui; quando il file
    /// intero è arrivato si passa al motore, nello stesso punto. Il server manda circa
    /// 1 MB al secondo: aspettare un FLAC intero voleva dire 20–40 secondi di silenzio.
    /// Non va mai fatto saltare: in un FLAC AVPlayer suona secondi prima di dove dice
    /// (`.claude/kb/pitfalls.md`). Per partire non da zero lo stream arriva già tagliato da
    /// Ruscello (`stream?timeOffset=`), e il suo tempo conta da `starterBase`.
    private var starter: AVPlayer?
    private var starterWatch: [NSObjectProtocol] = []
    /// Il punto del brano in cui comincia lo stream in corso, in secondi.
    private var starterBase = 0.0
    /// I millisecondi chiesti al server per lo stream tagliato, nil se parte da zero.
    private var starterCut: Int?

    /// Dove comincia davvero uno stream chiesto a `ms`: Ruscello taglia sul frame che contiene
    /// quell'istante (`ruscello/src/flaccut.ts`, la stessa aritmetica intera). I FLAC di
    /// Deezer sono a 44,1 kHz in blocchi da 4096; a file arrivato si rifà coi suoi numeri.
    static func cutStart(ms: Int, rate: Int = 44100, block: Int = 4096) -> Double {
        Double(ms * rate / 1000 / block * block) / Double(rate)
    }

    /// Frequenza e lunghezza dei blocchi di un FLAC a blocchi fissi, dal suo STREAMINFO.
    static func flacGrid(_ url: URL) -> (rate: Int, block: Int)? {
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe), d.count > 21,
              d.prefix(4) == Data("fLaC".utf8), d[4] & 0x7f == 0 else { return nil }
        let block = Int(d[8]) << 8 | Int(d[9])
        let rate = Int(d[18]) << 12 | Int(d[19]) << 4 | Int(d[20]) >> 4
        guard block > 0, rate > 0, block == Int(d[10]) << 8 | Int(d[11]) else { return nil }
        return (rate, block)
    }

    /// Il punto del brano a cui è lo streaming.
    private func starterTime(_ player: AVPlayer) -> Double { starterBase + player.currentTime().seconds }

    /// Da dove parte in streaming un brano che non è ancora sul telefono; nil se c'è già.
    private func stream(for song: Song) -> URL? {
        let quality = isOnCellular() ? cellularQuality : quality
        guard !isOffline(), localFileResolver?(song.id) == nil, !cache.has(song, quality: quality),
              var url = client?.streamURL(for: song.id, quality: quality) else { return nil }
        if PrivateSession.shared.isOn { url.append(queryItems: [URLQueryItem(name: "privata", value: "1")]) }
        return url
    }

    private func startStarter(_ url: URL, at seconds: Double, play: Bool = true) {
        var url = url
        starterCut = seconds > 0 ? Int((seconds * 1000).rounded()) : nil
        starterBase = starterCut.map { Self.cutStart(ms: $0) } ?? 0
        if let ms = starterCut {
            url.append(queryItems: [URLQueryItem(name: "timeOffset", value: String(format: "%d.%03d", ms / 1000, ms % 1000))])
        }
        let item = AVPlayerItem(url: url)
        // basta poco margine: il resto della banda serve al file intero
        item.preferredForwardBufferDuration = 8
        let player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = false
        player.automaticallyWaitsToMinimizeStalling = true
        let center = NotificationCenter.default
        starterWatch = [
            center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.starter === player else { return }
                    self.stopStarter()
                    self.isPlaying = false
                    self.trackEnded()
                }
            },
            // caduto a metà brano (un elemento mai partito lo vede l'orologio, `observePlayer`)
            center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.starter === player else { return }
                    self.starterFailed()
                }
            }
        ]
        starter = player
        applyVolume()
        if play { player.play() }
    }

    /// Un salto mentre il brano è ancora in streaming: lo streaming riparte dal server già
    /// tagliato lì, invece di saltare lui.
    private func restream(at seconds: Double) {
        stopStarter()
        // si stava già passando al motore: il file c'è, suona lui
        guard !audio.hasFile else { return applyVolume() }
        // senza taglio (non è Ruscello) si aspetta il file intero
        guard let song = currentSong, seconds == 0 || ruscello != nil, let url = stream(for: song) else {
            isBuffering = isPlaying
            return
        }
        startStarter(url, at: seconds, play: isPlaying)
    }

    private func stopStarter() {
        starter?.pause()
        starter = nil
        starterWatch.forEach { NotificationCenter.default.removeObserver($0) }
        starterWatch = []
    }
    /// La voce caricata nel motore (può restare indietro a `q` mentre il file arriva).
    private var loadedKey: Int?
    /// Il brano dopo, già passato al motore (o in arrivo).
    private var preloadedKey: Int?
    /// Il file del brano in corso non è arrivato (perché): resta solo lo streaming.
    private var fileError: Error?
    private var clock: Timer?
    /// Cresce a ogni salto nel brano: Connect lo dice agli altri dispositivi.
    @Published private(set) var seeks = 0
    /// Cresce ogni volta che l'audio parte qui: per Connect la musica è di questo dispositivo.
    @Published private(set) var starts = 0
    /// Il volume scelto (Connect); al motore va moltiplicato per la normalizzazione.
    @Published var volume: Float = 1 { didSet { applyVolume() } }
    var normalize = true { didSet { applyVolume() } }
    var loudness: Loudness = .normal { didSet { applyVolume() } }
    /// ReplayGain del brano in corso, in dB.
    private var gain: Double?
    /// I ReplayGain già chiesti al server (nelle liste mancano), per brano.
    private var gains: [String: Double] = [:]
    private var glide: Task<Void, Never>?

    private var level: Float { max(0, min(1, volume)) * (normalize ? loudness.factor(gain: gain) : 1) }

    /// ponytail: nel passaggio gapless il livello cambia qualche millisecondo dopo l'attacco
    /// (alla notifica del motore); un guadagno per segmento se si sente.
    private func applyVolume() {
        glide?.cancel()
        audio.volume = level
        starter?.volume = level
    }

    /// Al livello nuovo in mezzo secondo: a brano già partito uno scatto di qualche dB si sente.
    private func glideVolume() {
        glide?.cancel()
        let from = audio.volume, to = level
        glide = Task {
            for step in 1...12 {
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled else { return }
                let v = from + (to - from) * Float(step) / 12
                audio.volume = v
                starter?.volume = v
            }
        }
    }

    /// Il ReplayGain di un brano, chiesto al server una volta sola.
    private func fetchGain(_ song: Song) async -> Double? {
        if let known = song.replayGain?.trackGain ?? gains[song.id] { return known }
        guard normalize, let client, let fresh = try? await client.song(id: song.id, gain: true).replayGain?.trackGain else { return nil }
        gains[song.id] = fresh
        return fresh
    }

    /// Il livello del brano che parte: quello già noto (`syncPreload` lo chiede in anticipo per
    /// il successivo), altrimenti il tipico finché arriva.
    private func loadGain(_ song: Song) {
        gain = song.replayGain?.trackGain ?? gains[song.id]
        applyVolume()
        guard gain == nil else { return }
        Task {
            guard let fresh = await fetchGain(song), currentSong?.id == song.id else { return }
            gain = fresh
            if isPlaying, !isBuffering { glideVolume() } else { applyVolume() }
        }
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

    // MARK: - Avvio riproduzione

    /// Sostituisce la coda e parte dal brano indicato.
    func play(songs: [Song], startAt index: Int = 0, context: PlaybackContext) {
        guard !songs.isEmpty else { return }
        // lo Smart Shuffle resta scelto e riparte con la sorgente nuova, dove vale
        let smart = q.smart
        self.context = context
        var fresh = PlayQueue.start(songs, at: index, shuffle: q.shuffle)
        fresh.smart = smart
        q = fresh
        if smartEnabled { suggest() }
        if remote != nil { return sendSession(play: true) }
        loadCurrent(autoplay: true)
    }

    /// Come Spotify: casuale, poi Smart Shuffle (dove vale), poi spento. Riordina la coda,
    /// non avvia un brano.
    /// `smartOk` è per il tasto nella testata di una pagina che non sta suonando: lo smart
    /// resta scelto e parte con quella pagina.
    func toggleShuffle(smartOk pageSmartOk: Bool? = nil) {
        if !q.shuffle {
            q = q.settingShuffle(true)
        } else if pageSmartOk ?? smartOk, q.smart != true {
            q.smart = true
            if smartEnabled { suggest() }
        } else {
            var off = q.settingShuffle(false)
            off.smart = nil
            q = off
        }
        changed()
    }

    // MARK: - Smart Shuffle e Autoplay (webapp `lib/smart.ts`, `lib/autoplay.svelte.ts`)

    /// Lo Smart Shuffle vale nei "Brani che ti piacciono" e nelle playlist (non i mix) da 15 brani in su.
    var smartOk: Bool {
        guard ruscello != nil, let id = context.id else { return false }
        return (context.kind == .liked || (context.kind == .playlist && !id.hasPrefix("mx-"))) && q.source.count >= 15
    }
    var smartEnabled: Bool { q.shuffle && q.smart == true && smartOk }
    /// Il brano in corso è un consiglio dello Smart Shuffle ("+" e "✕" nel lettore).
    var isCurrentSuggested: Bool { q.current?.isSuggested == true }

    private struct SongsPayload: Decodable { let song: [Song]? }

    /// I consigli del server fra i brani ancora da suonare. Se intanto la sorgente è
    /// cambiata non servono più.
    private func suggest() {
        guard let ruscello, let id = context.id else { return }
        let first = q.source.first?.key
        Task {
            let songs = (try? await ruscello.get("smart/\(id)", as: SongsPayload.self))?.song ?? []
            guard smartEnabled, context.id == id, q.source.first?.key == first else { return }
            if songs.isEmpty {
                toast(t("Consigli non disponibili"))
                q.smart = nil
            } else {
                q = q.sprinkling(songs)
            }
        }
    }

    private func hidden(_ method: String, _ contesto: String, _ id: String) async throws {
        try await ruscello?.send(method, "nascosti", json: ["contesto": contesto, "id": id])
    }

    private func isFrom(_ context: PlaybackContext) -> Bool {
        self.context.kind == context.kind && self.context.id == context.id
    }

    /// Il "✕" su un consiglio, dal lettore o da una pagina: via dalla coda e mai più
    /// consigliato in quella playlist.
    func hideSuggestion(_ song: Song, in context: PlaybackContext) {
        guard let id = context.id else { return }
        if isFrom(context) {
            for entry in q.upcoming where entry.isSuggested && entry.song.id == song.id { q = q.removing(entry.key) }
        }
        Task {
            do {
                try await hidden("POST", id, song.id)
                toast(t("Non verrà più consigliato in %@", context.title)) { [weak self] in
                    Task { try? await self?.hidden("DELETE", id, song.id) }
                }
            } catch {
                toast(t("Non è stato possibile salvare"))
            }
        }
    }

    /// Il "+" su un consiglio: in una playlist tua entra nella playlist, altrove diventa un
    /// "mi piace"; in coda resta come brano della sorgente. Restituisce i simili consigliati
    /// al suo posto, nil se non si è potuto salvare.
    @discardableResult
    func addSuggestion(_ song: Song, in context: PlaybackContext) async -> [Song]? {
        guard let ruscello, let client, let id = context.id else { return nil }
        // con la rete lenta il "+" toccato più volte metteva il brano più volte in playlist
        let busy = "\(id)/\(song.id)"
        guard addingSuggestions.insert(busy).inserted else { return nil }
        defer { addingSuggestions.remove(busy) }
        let own = context.kind == .playlist && !id.hasPrefix("dp-")
        if own {
            guard (try? await client.addToPlaylist(id, songIds: [song.id])) != nil else {
                toast(t("Non è stato possibile salvare"))
                return nil
            }
        } else if !isLiked(song) {
            toggleLike(song)
        }
        if isFrom(context) {
            for entry in q.list where entry.isSuggested && entry.song.id == song.id { q = q.keeping(entry.key) }
        }
        let more = (try? await ruscello.get("smart/\(id)/simili/\(song.id)", as: SongsPayload.self))?.song ?? []
        if !more.isEmpty, smartEnabled, isFrom(context) {
            // prima dei vecchi consigli, nei prossimi posti
            let old = q.upcoming.filter { e in e.isSuggested && !more.contains { $0.id == e.song.id } }.map(\.song)
            q = q.sprinkling(more + old)
        }
        let place = own ? context.title : t("Brani che ti piacciono")
        toast(more.isEmpty
            ? t("Aggiunto a %@", place)
            : t("Aggiunto a %@. Ti abbiamo consigliato altri %lld brani simili.", place, more.count))
        return more
    }

    /// Dal lettore grande, sul consiglio in corso: il "✕" passa anche al brano dopo.
    func rejectCurrentSuggestion() {
        guard let entry = q.current, entry.isSuggested else { return }
        let context = self.context
        next()
        hideSuggestion(entry.song, in: context)
    }

    func keepCurrentSuggestion() {
        guard let entry = q.current, entry.isSuggested else { return }
        let context = self.context
        Task { await addSuggestion(entry.song, in: context) }
    }

    /// Un consiglio toccato in una pagina: parte lui, poi la sorgente in Smart Shuffle.
    func playSuggestion(_ song: Song, songs: [Song], context: PlaybackContext) {
        self.context = context
        var fresh = PlayQueue.startShuffled(songs)
        fresh.smart = true
        var first = PlayQueue.entry(song)
        first.suggested = true
        fresh.list.insert(first, at: 0)
        q = fresh
        if smartEnabled { suggest() }
        if remote != nil { return sendSession(play: true) }
        loadCurrent(autoplay: true)
    }

    /// I consigli dello Smart Shuffle per una pagina (gli stessi che arrivano in coda).
    func smartPicks(for id: String) async -> [Song] {
        (try? await ruscello?.get("smart/\(id)", as: SongsPayload.self))?.song ?? []
    }

    /// "Consigliati" in fondo a una playlist propria; `page` conta gli Aggiorna.
    func recommended(for id: String, page: Int) async -> [Song] {
        (try? await ruscello?.get("consigliati/\(id)", query: [URLQueryItem(name: "pagina", value: "\(page)")], as: SongsPayload.self))?.song ?? []
    }

    /// Il brano per cui Autoplay ha già chiesto: una volta sola, anche senza risposta.
    private var autoplayAskedFor: Int?

    /// Quando parte l'ultimo brano della coda, dietro arrivano brani simili: la musica
    /// continua. Non con la ripetizione (la coda non finisce mai).
    private func maybeAutoplay() {
        guard autoplayEnabled, repeatMode == .off, !isRestoring, remote == nil, let ruscello,
              let entry = q.current, q.upcoming.isEmpty, autoplayAskedFor != entry.key
        else { return }
        autoplayAskedFor = entry.key
        let tracks = { (entries: ArraySlice<PlayQueue.Entry>, max: Int) in
            entries.map(\.song.id).filter { $0.hasPrefix("tr-") }.suffix(max).joined(separator: ",")
        }
        let query = [
            URLQueryItem(name: "brani", value: tracks(q.list.prefix(q.index + 1), 10)),
            URLQueryItem(name: "escludi", value: tracks(q.list[...], 500))
        ]
        Task {
            guard let songs = (try? await ruscello.get("autoplay", query: query, as: SongsPayload.self))?.song,
                  q.current?.key == entry.key, q.upcoming.isEmpty
            else { return }
            q = q.autoplaying(songs)
        }
    }

    /// Avvia una coda mescolata (pulsante shuffle grande delle intestazioni).
    func playShuffled(songs: [Song], context: PlaybackContext) {
        guard !songs.isEmpty else { return }
        self.context = context
        q = .startShuffled(songs)
        if remote != nil { return sendSession(play: true) }
        loadCurrent(autoplay: true)
    }

    // MARK: - Comandi di trasporto

    func togglePlayPause() {
        guard hasActiveTrack else { return }
        isPlaying ? pause() : resume()
    }

    func resume() {
        if remote != nil { return remoteCommand("play") }
        guard let entry = q.current else { return }
        startedAt = Date()
        if let starter {
            starter.play()
            isPlaying = true
            starts += 1
            updateNowPlayingPlaybackState()
            return report("playing")
        }
        // dopo una sessione ripresa il file non è ancora nel motore
        guard loadedKey == entry.key, audio.hasFile else { return loadCurrent(autoplay: true, startAt: elapsed) }
        audio.play()
        isPlaying = true
        starts += 1
        updateNowPlayingPlaybackState()
        report("playing")
    }

    func pause() {
        if remote != nil { return remoteCommand("pause") }
        let wasPlaying = isPlaying
        starter?.pause()
        audio.pause()
        isPlaying = false
        if wasPlaying { report("paused") }
        updateNowPlayingPlaybackState()
        saveState()
    }

    /// Il pulsante avanti ignora il repeat-one e passa comunque al brano dopo.
    func next() {
        if remote != nil { return remoteCommand("next") }
        advance(by: 1, repeat: repeatMode == .one ? .all : repeatMode)
    }

    /// Torna indietro solo se sono passati meno di 3 secondi, altrimenti riparte da capo.
    func previous() {
        if remote != nil { return remoteCommand("previous") }
        if elapsed > 3 {
            seek(to: 0)
            return
        }
        advance(by: -1, repeat: repeatMode)
    }

    func seek(to seconds: Double) {
        let target = max(0, seconds)
        if remote != nil {
            remoteClock.position = target
            remoteClock.at = Date()
            elapsed = target
            return remoteCommand("seek", target)
        }
        // un file ancora in arrivo partirà da qui (`loadCurrent` legge `elapsed`)
        elapsed = target
        seeks += 1
        if starter != nil { restream(at: target) }
        audio.seek(to: target)
        updateNowPlayingPlaybackState()
        if audio.hasFile || starter != nil { report(isPlaying ? "playing" : "paused") }
        saveState(force: true)
    }

    func seek(toFraction fraction: Double) {
        guard duration > 0 else { return }
        seek(to: duration * fraction)
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
        changed()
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
        if remote != nil { return sendSession(play: wasEmpty) }
        // Nessuna sorgente: la coda manuale è tutto ciò che c'è.
        if wasEmpty { loadCurrent(autoplay: true) }
    }

    /// Quanti brani, subito dopo quello in corso, vengono dalla coda manuale.
    var manualCount: Int { q.upcoming.filter(\.isManual).count }

    func remove(key: Int) {
        q = q.removing(key)
        changed()
    }

    /// Sposta una voce in arrivo: `from` e `to` contano da quella dopo il brano in corso,
    /// e `to` è la posizione dopo averla tolta.
    func moveUpcoming(from: Int, to: Int) {
        q = q.moving(from: from, to: to)
        changed()
    }

    /// Salta direttamente a un brano della coda (tap su una riga della schermata Coda).
    func jump(to index: Int) {
        guard q.list.indices.contains(index) else { return }
        q.index = index
        if remote != nil { return sendSession(play: true) }
        loadCurrent(autoplay: true)
    }

    func clearQueueAfterCurrent() {
        q = q.clearingUpcoming()
        changed()
    }

    // MARK: - Connect (webapp `lib/player.svelte.ts`)

    private func remoteCommand(_ name: String, _ value: any Encodable = JSONValue.null) {
        sendRemote?(name, value)
    }

    private struct SessionCommand: Encodable {
        let session: ConnectSession
        let play: Bool
    }

    private func sendSession(play: Bool) {
        remoteCommand("session", SessionCommand(session: ConnectSession(player: self), play: play))
    }

    /// Coda o ripetizione cambiate qui: se la musica è altrove, a lui.
    private func changed() {
        if remote != nil { sendSession(play: false) }
    }

    /// Una sessione arrivata da un altro dispositivo, con chiavi nuove come alla riapertura.
    private func adopt(_ s: ConnectSession) {
        q = s.q.renewed()
        context = s.playbackContext
        repeatMode = s.repeatMode
    }

    /// Qui arriva una sessione da suonare (dal dispositivo che comanda). Se il brano è lo
    /// stesso non si ricomincia; `play` fa partire da capo.
    func applySession(_ s: ConnectSession, play: Bool) {
        let before = currentSong?.id
        adopt(s)
        if play || currentSong?.id != before { loadCurrent(autoplay: true) } else { saveState(force: true) }
    }

    /// In copia: la coda di chi suona.
    func mirrorSession(_ s: ConnectSession) { adopt(s) }

    /// In copia: brano, tempo e pausa di chi suona. Qui l'audio tace.
    func mirror(_ device: Remote, song: Song?, playing: Bool, position: Double, duration: Double) {
        remote = device
        stopStarter()
        audio.pause()
        audio.setNext(nil)
        // tornando a suonare qui il file si ricarica (`resume`)
        loadedKey = nil
        preloadedKey = nil
        if let song, currentSong?.id != song.id {
            let ahead = q.list.indices.dropFirst(q.index).first { q.list[$0].song.id == song.id }
            if let index = ahead ?? q.list.firstIndex(where: { $0.song.id == song.id }) {
                q.index = index
            } else {
                q = PlayQueue(list: [PlayQueue.entry(song)], index: 0, source: [], shuffle: q.shuffle)
            }
        }
        isPlaying = playing
        isBuffering = false
        self.duration = duration > 0 ? duration : Double(currentSong?.duration ?? 0)
        remoteClock = (position, Date(), playing)
        elapsed = position
    }

    /// Chi suonava se n'è andato o si è fermato del tutto: qui resta la sua coda, in pausa.
    func endRemote() {
        guard remote != nil else { return }
        remote = nil
        isPlaying = false
    }

    /// La musica di un altro dispositivo, da suonare qui da `seconds`.
    func takeOver(_ s: ConnectSession, at seconds: Double) {
        remote = nil
        adopt(s)
        loadCurrent(autoplay: true, startAt: seconds)
    }

    /// "Ascolta qui": la musica passa a questo telefono, da dov'era.
    func playHere() {
        remote = nil
        loadCurrent(autoplay: true, startAt: elapsed)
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

    /// Il file del brano: quello scaricato, o dalla cache di riproduzione.
    private func file(for song: Song, ahead: Bool = false) async throws -> URL {
        if let local = localFileResolver?(song.id) { return local }
        guard let client else { throw URLError(.userAuthenticationRequired) }
        let quality = isOnCellular() ? cellularQuality : quality
        return try await cache.file(for: song, quality: quality, client: client, ahead: ahead, isPrivate: PrivateSession.shared.isOn)
    }

    /// Il primo brano da `index` in poi che si può suonare.
    private func playable(from index: Int) -> Int? {
        q.list.indices.dropFirst(index).first { canPlay(q.list[$0].song) }
    }

    /// Espliciti spenti e nascosti qui no; senza rete, come Spotify, solo i brani già sul
    /// telefono: gli altri non si provano nemmeno.
    private func canPlay(_ song: Song) -> Bool {
        guard !skips(song, context) else { return false }
        guard isOffline() else { return true }
        return localFileResolver?(song.id) != nil
            || cache.has(song, quality: isOnCellular() ? cellularQuality : quality)
    }

    /// `retry`: lo stesso brano che riprova dopo un errore di rete, non un nuovo ascolto.
    private func loadCurrent(autoplay: Bool, startAt seconds: Double = 0, retry: Bool = false) {
        guard var entry = q.current else { return }
        // espliciti spenti, brano nascosto qui o non scaricato senza rete: si passa al primo
        // che si può suonare, come Spotify
        if autoplay, !canPlay(entry.song) {
            guard let index = playable(from: q.index + 1) else {
                stopStarter()
                audio.pause()
                isPlaying = false
                elapsed = 0
                updateNowPlayingPlaybackState()
                if isOffline() { toast(t("Non sei in linea")) }
                return
            }
            q.index = index
            entry = q.list[index]
        }
        stopStarter()
        audio.pause()
        loadedKey = entry.key
        preloadedKey = nil
        fileError = nil
        audio.setNext(nil)
        scrobbledSongId = nil
        isBuffering = true
        elapsed = seconds
        duration = Double(entry.song.duration ?? 0)
        loadGain(entry.song)
        if autoplay {
            isPlaying = true
            if !retry {
                starts += 1
                startedAt = Date()
            }
        }
        if !retry { announce(entry.song, autoplay: autoplay) }
        // non è ancora sul telefono: intanto parte in streaming, il file arriva dietro. Non da
        // zero solo con Ruscello, che taglia lo stream: altrove si aspetta il file intero
        if autoplay, seconds == 0 || ruscello != nil, let stream = stream(for: entry.song) {
            audio.unload()
            startStarter(stream, at: seconds)
            report("playing")
        }
        Task {
            do {
                // con lo streaming partito l'ascolto è quello: il file non conta due volte
                let url = try await file(for: entry.song, ahead: starter != nil)
                // nel frattempo si è passati ad altro
                guard loadedKey == entry.key else { return }
                let handoff = starter != nil
                // col file in mano si sa al campione dove lo stream tagliato era cominciato
                if let ms = starterCut, let grid = Self.flacGrid(url) { starterBase = Self.cutStart(ms: ms, rate: grid.rate, block: grid.block) }
                if let starter, isPlaying, starter.timeControlStatus == .playing, duration - starterTime(starter) > 2 {
                    try crossover(from: starter, to: url, key: entry.key)
                } else {
                    // `isPlaying` e `elapsed`: pausa o salto mentre il file arrivava
                    let at = starter.map { max(0, starterTime($0)) } ?? elapsed
                    try audio.load(url, at: at.isFinite ? at : elapsed, play: isPlaying)
                    stopStarter()
                }
                isBuffering = false
                duration = audio.duration
                if isPlaying, !handoff { report("playing") }
                updateNowPlayingInfo()
                syncPreload()
            } catch {
                guard loadedKey == entry.key else { return }
                // lo streaming suona comunque: si resta lì fino alla fine del brano
                // (se cade anche lui, `starterFailed`)
                fileError = error
                if starter != nil { return }
                unreadable(error)
            }
        }
    }

    /// Il brano in corso non si è potuto leggere. Come Spotify non si passa ad altro da soli
    /// (prima con la rete debole o nel passaggio Wi-Fi/dati la coda scorreva un brano al
    /// secondo): con la rete che va e viene il brano resta in caricamento e riparte da dove
    /// era quando torna; senza rete, o con un errore vero del server, si ferma lì con l'avviso.
    private func unreadable(_ error: Error?) {
        isBuffering = false
        guard let key = loadedKey, let error, Self.isNetworkError(error) else {
            return halt(t("Non è stato possibile riprodurre il brano"))
        }
        isBuffering = isPlaying
        Task {
            // ponytail: 5 prove a 2 s per decidere che la rete non c'è; se un passaggio
            // Wi-Fi/dati dura di più e si ferma per niente, è il numero da alzare
            for _ in 0..<5 {
                try? await Task.sleep(for: .seconds(2))
                // pausa, salto o il file arrivato nel frattempo: ha deciso qualcun altro
                guard loadedKey == key, isPlaying, starter == nil, !audio.hasFile else { return }
                if !isOffline() { return loadCurrent(autoplay: true, startAt: elapsed, retry: true) }
            }
            guard loadedKey == key, isPlaying, starter == nil, !audio.hasFile else { return }
            halt(t("Non sei in linea"))
        }
    }

    /// Fermo sul brano in corso, con l'avviso del perché; Play lo riprova.
    private func halt(_ message: String) {
        isBuffering = false
        isPlaying = false
        updateNowPlayingPlaybackState()
        toast(message)
    }

    /// Errori della rete, non del brano: col segnale che torna il brano si legge.
    nonisolated static func isNetworkError(_ error: Error) -> Bool {
        let codes: [URLError.Code] = [
            .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost,
            .cannotFindHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive
        ]
        return (error as? URLError).map { codes.contains($0.code) } ?? false
    }

    /// Lo streaming è caduto (rete, o un server che risponde senza dimensione: AVPlayer lo
    /// rifiuta): prima restava il silenzio con il lettore che diceva di suonare. Si aspetta
    /// il file intero, e se nemmeno quello è arrivato il brano è illeggibile.
    private func starterFailed() {
        stopStarter()
        if let fileError { unreadable(fileError) } else { isBuffering = isPlaying }
    }

    /// Dallo streaming al motore senza che si senta. Prima il motore partiva dal tempo letto
    /// *prima* di avviarsi, e quel pezzetto si ripeteva. Ora è già acceso, parte a un'ora
    /// precisa dal punto in cui lo streaming sarà in quel momento, e i due si scambiano il
    /// volume in sei centesimi di secondo.
    /// ponytail: l'allineamento si fida della latenza dichiarata dall'uscita; se col Bluetooth
    /// si sente un'eco al passaggio, è `GaplessPlayer.latency` da tarare.
    private func crossover(from starter: AVPlayer, to url: URL, key: Int) throws {
        glide?.cancel()
        audio.warmUp()
        let lead = 0.25
        let at = starterTime(starter)
        let when = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: lead)
        // ciò che il motore rende a `when` si sente dopo la latenza: per allora lo streaming è lì
        try audio.load(url, at: at + lead + audio.latency, play: true, when: when)
        audio.volume = 0
        Task {
            try? await Task.sleep(for: .seconds(lead))
            // pausa, salto o un altro brano nel frattempo: ha già deciso qualcun altro
            if loadedKey == key, self.starter === starter, isPlaying {
                let full = level
                for step in 1...6 {
                    audio.volume = full * Float(step) / 6
                    starter.volume = full * Float(6 - step) / 6
                    try? await Task.sleep(for: .milliseconds(10))
                }
            }
            if self.starter === starter { stopStarter() }
            applyVolume()
        }
    }

    /// I brani che suoneranno da soli dopo questo, al più `n`, senza quelli da saltare.
    /// Niente con "ripeti uno" o il timer a fine brano: lì alla fine ci si ferma.
    private func upcoming(_ n: Int) -> [PlayQueue.Entry] {
        guard repeatMode != .one, !stopsAtEndOfTrack else { return [] }
        var out: [PlayQueue.Entry] = []
        var cursor = q
        while out.count < n,
              let step = cursor.step(1, repeat: repeatMode),
              let index = playable(from: step),
              index != q.index,
              !out.contains(where: { $0.key == q.list[index].key }) {
            cursor.index = index
            out.append(q.list[index])
        }
        return out
    }

    /// I brani dopo, scaricati in anticipo; il primo passa al motore, che lo attacca a questo.
    private func syncPreload() {
        guard loadedKey == q.current?.key, audio.hasFile else { return }
        let ahead = upcoming(isOnCellular() ? aheadCellular : aheadWifi)
        let wanted = ahead.first
        // gli altri si scaldano soltanto, uno alla volta: partiranno senza attesa
        let rest = Array(ahead.dropFirst())
        if rest.map(\.key) != warmKeys {
            let keys = rest.map(\.key)
            warmKeys = keys
            Task {
                for entry in rest {
                    guard warmKeys == keys else { return }
                    _ = try? await file(for: entry.song, ahead: true)
                }
            }
        }
        guard preloadedKey != wanted?.key else { return }
        preloadedKey = wanted?.key
        audio.setNext(nil)
        guard let wanted else { return }
        // il suo livello serve all'attacco: chiesto ora, al cambio c'è già e non scatta dopo
        Task { _ = await fetchGain(wanted.song) }
        Task {
            guard let url = try? await file(for: wanted.song, ahead: true), preloadedKey == wanted.key else { return }
            audio.setNext(url)
        }
    }

    /// Il motore è passato da solo al brano già programmato.
    private func adoptPreloaded() {
        guard let key = preloadedKey, let index = q.list.firstIndex(where: { $0.key == key }) else {
            // la coda è cambiata nell'ultimo istante: si riparte dal brano giusto
            return advance(by: 1, repeat: repeatMode)
        }
        preloadedKey = nil
        loadedKey = key
        q.index = index
        scrobbledSongId = nil
        elapsed = 0
        duration = audio.duration
        loadGain(q.list[index].song)
        announce(q.list[index].song, autoplay: true)
        report("playing")
        syncPreload()
    }

    /// Schermata di blocco, server, recenti e sessione salvata per il brano appena partito.
    private func announce(_ song: Song, autoplay: Bool) {
        updateNowPlayingInfo()
        if !isRestoring {
            notifyServerPlaybackStarted(song)
            if autoplay, !Self.isTesting, !PrivateSession.shared.isOn { RecentsStore.shared.record(song, context: context) }
        }
        saveState()
    }

    // MARK: - Osservazione del player

    private func observePlayer() {
        clock = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.remote != nil {
                    let c = self.remoteClock
                    if c.playing, !self.isScrubbing {
                        self.elapsed = min(self.duration > 0 ? self.duration : .infinity, c.position - c.at.timeIntervalSinceNow)
                    }
                    return
                }
                if let starter = self.starter {
                    if starter.currentItem?.status == .failed { return self.starterFailed() }
                    let playing = starter.timeControlStatus == .playing
                    if self.isBuffering == playing { self.isBuffering = !playing && self.isPlaying }
                    let t = self.starterTime(starter)
                    guard playing, t.isFinite, !self.isScrubbing else { return }
                    self.elapsed = t
                    self.maybeScrobble()
                    self.saveState()
                    return
                }
                guard self.audio.isPlaying else { return }
                self.audio.tick()
                guard !self.isScrubbing else { return }
                self.elapsed = self.audio.time
                self.maybeScrobble()
                self.saveState()
            }
        }
        audio.onAdvance = { [weak self] in self?.adoptPreloaded() }
        audio.onEnd = { [weak self] in self?.trackEnded() }
    }

    /// Il brano è finito e dietro non c'era niente di già attaccato.
    private func trackEnded() {
        report("stopped")
        if stopsAtEndOfTrack {
            pause()
            seek(to: 0)
            setSleepTimer(nil)
            return
        }
        if repeatMode == .one {
            // ponytail: finito in streaming (file mai arrivato) si ricarica da capo
            if audio.hasFile {
                seek(to: 0)
                audio.play()
                isPlaying = true
            } else {
                loadCurrent(autoplay: true)
            }
        } else {
            advance(by: 1, repeat: repeatMode)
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
        let isPrivate = PrivateSession.shared.isOn
        Task.detached { try? await client?.scrobble(songId: song.id, submission: false, isPrivate: isPrivate) }
    }

    /// Al server, a che punto è e se suona: play, pausa, salto, fine.
    private func report(_ state: String) {
        guard let client, let song = currentSong, !isRestoring else { return }
        let positionMs = Int(elapsed * 1000)
        let isPrivate = PrivateSession.shared.isOn
        Task.detached { try? await client.reportPlayback(songId: song.id, positionMs: positionMs, state: state, isPrivate: isPrivate) }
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

        // chiavi nuove: le salvate si scontrerebbero con le prossime
        restored = restored.renewed()
        q = restored
        context = session.context
        repeatMode = RepeatMode(rawValue: session.repeatMode) ?? .off

        // il file si prende al primo play (`resume`): niente download all'avvio
        loadedKey = nil
        elapsed = session.elapsed
        duration = Double(currentSong?.duration ?? 0)
        updateNowPlayingInfo()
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
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let info = note.userInfo ?? [:]
            let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            Task { @MainActor in self?.interruption(type, shouldResume: options.contains(.shouldResume)) }
        }
        // cuffie staccate: ci si ferma, come ogni app di musica, invece di suonare dall'altoparlante
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            guard reason == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                guard let self, self.remote == nil else { return }
                self.pause()
            }
        }
    }

    /// Vero se una chiamata (o un'altra app) ha fermato la musica che suonava.
    private var interruptedWhilePlaying = false

    /// Chiamate, sveglie, Siri, un'altra app che prende l'audio: il sistema ferma il motore.
    /// Alla fine si riprende solo se suonava e il sistema dice che si può.
    private func interruption(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        // in copia la musica è di un altro dispositivo: una chiamata qui non la ferma
        guard remote == nil else { return }
        switch type {
        case .began:
            interruptedWhilePlaying = isPlaying
            if isPlaying { pause() }
        case .ended:
            guard interruptedWhilePlaying, shouldResume else { return }
            interruptedWhilePlaying = false
            try? AVAudioSession.sharedInstance().setActive(true)
            // il motore fermato dal sistema non ha più i segmenti programmati: si riparte da qui
            audio.seek(to: elapsed)
            resume()
        default:
            break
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
        center.likeCommand.localizedTitle = t("Mi piace")
        center.likeCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, let song = self.currentSong else { return }
                self.toggleLike(song)
            }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
    }

    /// Il cuore della schermata di blocco segue il brano in corso e la libreria.
    func refreshLikeCommand() {
        MPRemoteCommandCenter.shared().likeCommand.isActive = currentSong.map(isLiked) ?? false
    }

    private func updateNowPlayingInfo() {
        refreshLikeCommand()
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
