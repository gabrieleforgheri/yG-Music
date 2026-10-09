import Foundation

/// La coda, con le regole della webapp (`ruscello/app/src/lib/queue.ts`) e di Spotify:
///   - "Riproduci dopo" e "Aggiungi alla coda" mettono i brani in una coda manuale, che sta
///     sempre subito dopo il brano in corso, prima del resto della sorgente, anche mescolata;
///   - avviare una sorgente nuova svuota la coda manuale;
///   - lo shuffle si accende e si spegne senza fermare il brano in corso.
/// Ogni voce ha una chiave sua: lo stesso brano può comparire due volte.
/// Smart Shuffle: i consigli (`suggested`) stanno fra i brani della sorgente, uno ogni tre,
/// ma non in `source`: spegnendo lo shuffle spariscono.
/// Ha la stessa forma JSON della webapp, così Connect la scambia così com'è.
struct PlayQueue: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var key: Int
        var song: Song
        var manual: Bool?
        var suggested: Bool?
        /// Aggiunta da Autoplay a coda finita, fuori dalla sorgente.
        var auto: Bool?

        var isManual: Bool { manual == true }
        var isSuggested: Bool { suggested == true }
        var isAuto: Bool { auto == true }
    }

    var list: [Entry] = []
    var index = 0
    /// La sorgente nell'ordine originale, per spegnere lo shuffle.
    var source: [Entry] = []
    var shuffle = false
    /// Smart Shuffle (sempre con shuffle acceso).
    var smart: Bool?

    typealias Random = () -> Double
    static let systemRandom: Random = { Double.random(in: 0..<1) }

    private static var nextKey = 1
    static func entry(_ song: Song, manual: Bool = false) -> Entry {
        defer { nextKey += 1 }
        return Entry(key: nextKey, song: song, manual: manual ? true : nil)
    }
    /// La stessa voce con una chiave nuova (riapertura, Connect).
    static func renew(_ e: Entry) -> Entry {
        var r = e
        r.key = entry(e.song).key
        return r
    }

    /// Tutte le voci con chiavi nuove, le stesse in lista e sorgente.
    func renewed() -> PlayQueue {
        var keys: [Int: Int] = [:]
        let renew = { (e: Entry) -> Entry in
            var r = e
            if let key = keys[e.key] { r.key = key } else { r = Self.renew(e); keys[e.key] = r.key }
            return r
        }
        var q = self
        q.list = list.map(renew)
        q.source = source.map(renew)
        return q
    }

    /// Fisher-Yates; `random` si cambia nei test.
    static func shuffled<T>(_ items: [T], _ random: Random = systemRandom) -> [T] {
        var out = items
        guard out.count > 1 else { return out }
        for i in stride(from: out.count - 1, to: 0, by: -1) {
            out.swapAt(i, Int(random() * Double(i + 1)))
        }
        return out
    }

    var current: Entry? { list.indices.contains(index) ? list[index] : nil }
    var upcoming: [Entry] { list.indices.contains(index) ? Array(list[(index + 1)...]) : [] }
    private var pendingManual: [Entry] { upcoming.filter(\.isManual) }
    private var head: [Entry] { Array(list.prefix(index + 1)) }

    /// Una sorgente nuova, partendo da `startAt`. Con lo shuffle il brano scelto resta primo
    /// e il resto si mescola dietro.
    static func start(_ songs: [Song], at startAt: Int, shuffle: Bool, random: Random = systemRandom) -> PlayQueue {
        let source = songs.map { entry($0) }
        guard !source.isEmpty else { return PlayQueue(shuffle: shuffle) }
        let i = min(max(startAt, 0), source.count - 1)
        guard shuffle else { return PlayQueue(list: source, index: i, source: source, shuffle: false) }
        var rest = source
        rest.remove(at: i)
        return PlayQueue(list: [source[i]] + shuffled(rest, random), index: 0, source: source, shuffle: true)
    }

    /// Il bottone shuffle delle intestazioni: tutto mescolato, dal primo.
    static func startShuffled(_ songs: [Song], random: Random = systemRandom) -> PlayQueue {
        let source = songs.map { entry($0) }
        return PlayQueue(list: shuffled(source, random), index: 0, source: source, shuffle: true)
    }

    func settingShuffle(_ on: Bool, random: Random = systemRandom) -> PlayQueue {
        var q = self
        q.shuffle = on
        guard on != shuffle, let cur = current else { return q }
        let manual = pendingManual
        if on {
            q.list = [cur] + manual + Self.shuffled(source.filter { $0.key != cur.key }, random)
            q.index = 0
        } else if let at = source.firstIndex(where: { $0.key == cur.key }) {
            q.list = Array(source[...at]) + manual + Array(source[(at + 1)...])
            q.index = at
        } else {
            q.list = [cur] + manual + source
            q.index = 0
        }
        return q
    }

    /// Smart Shuffle: i consigli fra le voci della sorgente ancora da suonare, uno ogni
    /// `every`. Quelli di prima si tolgono; brano in corso e coda manuale non si toccano.
    func sprinkling(_ songs: [Song], every: Int = 3) -> PlayQueue {
        let rest = upcoming.filter { !$0.isManual && !$0.isSuggested }
        var extra = songs.filter { $0.id != current?.song.id }.map { song -> Entry in
            var e = Self.entry(song)
            e.suggested = true
            return e
        }
        var mixed: [Entry] = []
        for (i, e) in rest.enumerated() {
            mixed.append(e)
            if (i + 1) % every == 0, !extra.isEmpty { mixed.append(extra.removeFirst()) }
        }
        var q = self
        q.list = head + pendingManual + mixed
        return q
    }

    /// Il "+" su un consiglio: diventa un brano della sorgente come gli altri.
    func keeping(_ key: Int) -> PlayQueue {
        guard let i = list.firstIndex(where: { $0.key == key }), list[i].isSuggested else { return self }
        var q = self
        q.list[i].suggested = nil
        q.source.append(q.list[i])
        return q
    }

    enum Where { case next, last }

    /// "Riproduci dopo": in testa alla coda manuale. "Aggiungi alla coda": in fondo alla
    /// coda manuale, sempre prima della sorgente.
    func enqueuing(_ songs: [Song], _ position: Where) -> PlayQueue {
        let added = songs.map { Self.entry($0, manual: true) }
        guard !list.isEmpty else { return PlayQueue(list: added, index: 0, source: [], shuffle: shuffle) }
        let manual = pendingManual
        var q = self
        q.list = head + (position == .next ? added + manual : manual + added) + upcoming.filter { !$0.isManual }
        return q
    }

    /// Toglie una voce che deve ancora suonare.
    func removing(_ key: Int) -> PlayQueue {
        guard let i = list.firstIndex(where: { $0.key == key }), i > index else { return self }
        var q = self
        q.list.remove(at: i)
        q.source.removeAll { $0.key == key }
        return q
    }

    /// Sposta una voce fra quelle in arrivo (indici relativi a `upcoming`, `to` dopo la
    /// rimozione). Una voce portata fra i manuali diventa manuale, e viceversa, come nella
    /// coda di Spotify dove la sezione decide cos'è.
    func moving(from: Int, to: Int) -> PlayQueue {
        var next = upcoming
        guard next.indices.contains(from) else { return self }
        var moved = next.remove(at: from)
        let to = min(max(to, 0), next.count)
        // sul confine fra le due sezioni la voce resta quello che era
        let manualLeft = next.filter(\.isManual).count
        moved.manual = to < manualLeft || (to == manualLeft && moved.isManual) ? true : nil
        next.insert(moved, at: to)
        var q = self
        q.list = head + next
        return q
    }

    /// Autoplay, come Spotify: brani simili dopo tutto il resto, fuori dalla sorgente (una
    /// sorgente nuova o lo shuffle li tolgono); lo stesso brano due volte si salta.
    func autoplaying(_ songs: [Song]) -> PlayQueue {
        var have = Set(list.map(\.song.id))
        let added = songs.filter { have.insert($0.id).inserted }.map { song -> Entry in
            var e = Self.entry(song)
            e.auto = true
            return e
        }
        guard !added.isEmpty else { return self }
        var q = self
        q.list += added
        return q
    }

    func clearingUpcoming() -> PlayQueue {
        var q = self
        q.list = head
        return q
    }

    /// L'indice dopo un passo, o nil a fine coda senza ripetizione.
    func step(_ delta: Int, repeat mode: RepeatMode) -> Int? {
        let target = index + delta
        if list.indices.contains(target) { return target }
        if mode == .off { return delta < 0 ? 0 : nil }
        return delta < 0 ? list.count - 1 : 0
    }
}
