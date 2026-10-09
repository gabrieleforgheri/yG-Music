import AVFoundation

/// Suona file locali con AVAudioEngine: salti al campione esatto e brani attaccati senza
/// stacchi, perché il successivo è programmato sul nodo dietro al corrente.
/// AVPlayer con i FLAC di Ruscello sbagliava il punto dei salti (e il testo con lui) e
/// lasciava uno stacco fra i brani, anche da file scaricato.
@MainActor
final class GaplessPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var format: AVAudioFormat?

    private var current: AVAudioFile?
    /// Frame del file da cui parte il segmento in corso.
    private var startFrame: AVAudioFramePosition = 0
    /// Campioni del nodo suonati prima del segmento in corso (da play dopo stop).
    private var nodeOffset: AVAudioFramePosition = 0
    private var currentFrames: AVAudioFramePosition = 0
    /// Il successivo: si programma sul nodo solo negli ultimi secondi, così cambiare la
    /// coda prima non costa niente.
    private var next: AVAudioFile?
    private var nextScheduled = false
    /// Cresce a ogni stop: i completamenti dei segmenti di prima si ignorano.
    private var generation = 0
    /// Il tempo quando il nodo non suona (pausa, prima del primo campione).
    private var pausedAt: Double = 0
    /// L'ultimo tempo letto mentre suonava: dopo un cambio d'uscita il nodo non lo sa più.
    private var lastKnown: Double = 0

    private(set) var isPlaying = false
    var hasFile: Bool { current != nil }

    /// Il corrente è finito ed è partito il successivo già programmato.
    var onAdvance: (() -> Void)?
    /// Il corrente è finito e dietro non c'era niente.
    var onEnd: (() -> Void)?

    var volume: Float {
        get { node.volume }
        set { node.volume = newValue }
    }

    init() {
        engine.attach(node)
        // cuffie collegate o staccate, AirPods: il motore si ferma e va riavviato
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.recover() }
        }
    }

    var duration: Double {
        guard let current else { return 0 }
        return Double(current.length) / current.processingFormat.sampleRate
    }

    var time: Double {
        guard let current else { return 0 }
        guard isPlaying else { return pausedAt }
        // motore fermato dal sistema (chiamata, cambio d'uscita): vale l'ultimo tempo letto
        guard let last = node.lastRenderTime, let t = node.playerTime(forNodeTime: last) else { return lastKnown }
        let played = max(0, t.sampleTime - nodeOffset)
        return min(Double(startFrame + played) / current.processingFormat.sampleRate, duration)
    }

    func load(_ url: URL, at seconds: Double, play: Bool) throws {
        let file = try AVAudioFile(forReading: url)
        current = file
        next = nil
        restart(at: seconds, play: play)
    }

    func play() {
        guard current != nil, !isPlaying else { return }
        if !engine.isRunning { try? engine.start() }
        node.play()
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        pausedAt = time
        node.pause()
        engine.pause()
        isPlaying = false
    }

    /// Toglie il file: il brano di prima non deve poter ripartire mentre arriva quello nuovo.
    func unload() {
        generation += 1
        node.stop()
        current = nil
        next = nil
        nextScheduled = false
        isPlaying = false
        pausedAt = 0
        lastKnown = 0
    }

    func seek(to seconds: Double) {
        guard current != nil else { return }
        restart(at: seconds, play: isPlaying)
    }

    /// Il file da suonare dopo, o nil. Uno già programmato si toglie solo fermando il nodo:
    /// si riparte dal punto in cui si era.
    func setNext(_ url: URL?) {
        guard url != next?.url else { return }
        next = url.flatMap { try? AVAudioFile(forReading: $0) }
        if nextScheduled { restart(at: time, play: isPlaying) }
    }

    /// Da chiamare spesso mentre suona: negli ultimi secondi programma il successivo.
    func tick() {
        if isPlaying { lastKnown = time }
        guard !nextScheduled, let next, let current, duration - time < 10 else { return }
        // un formato diverso (frequenza, canali) vuole un altro collegamento: niente gapless,
        // a fine brano parte da capo
        guard next.processingFormat == current.processingFormat else { return }
        schedule(next, from: 0)
        nextScheduled = true
    }

    // MARK: Interno

    private func restart(at seconds: Double, play: Bool) {
        guard let current else { return }
        generation += 1
        node.stop()
        let f = current.processingFormat
        if format != f {
            engine.disconnectNodeOutput(node)
            engine.connect(node, to: engine.mainMixerNode, format: f)
            format = f
        }
        startFrame = min(max(0, AVAudioFramePosition(seconds * f.sampleRate)), current.length)
        currentFrames = current.length - startFrame
        nodeOffset = 0
        nextScheduled = false
        pausedAt = Double(startFrame) / f.sampleRate
        lastKnown = pausedAt
        schedule(current, from: startFrame)
        isPlaying = false
        if play {
            self.play()
        } else {
            engine.prepare()
        }
    }

    private func schedule(_ file: AVAudioFile, from frame: AVAudioFramePosition) {
        let gen = generation
        let finished = { [weak self] in
            // il successivo, una volta promosso, finisce da corrente
            guard let self, gen == self.generation, file === self.current else { return }
            self.currentFinished()
        }
        let count = AVAudioFrameCount(max(0, file.length - frame))
        guard count > 0 else {
            DispatchQueue.main.async(execute: finished)
            return
        }
        node.scheduleSegment(file, startingFrame: frame, frameCount: count, at: nil, completionCallbackType: .dataPlayedBack) { _ in
            Task { @MainActor in finished() }
        }
    }

    private func currentFinished() {
        if nextScheduled, let next {
            nodeOffset += currentFrames
            current = next
            self.next = nil
            nextScheduled = false
            startFrame = 0
            currentFrames = next.length
            onAdvance?()
        } else {
            pausedAt = duration
            node.stop()
            engine.pause()
            isPlaying = false
            onEnd?()
        }
    }

    private func recover() {
        guard current != nil else { return }
        let at = isPlaying ? lastKnown : pausedAt
        let wasPlaying = isPlaying
        format = nil
        try? engine.start()
        restart(at: at, play: wasPlaying)
    }
}
