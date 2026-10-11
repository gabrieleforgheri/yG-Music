import Foundation

#if DEBUG
/// Accesso automatico usato solo durante lo sviluppo, per aprire l'app già connessa
/// e poter controllare le schermate. Le credenziali arrivano dall'ambiente di lancio,
/// non sono scritte nel codice, e questo file non viene compilato in Release.
enum DebugAutoLogin {

    static var credentials: Credentials? {
        let environment = ProcessInfo.processInfo.environment
        guard let server = environment["YGMUSIC_SERVER"],
              let username = environment["YGMUSIC_USER"],
              let password = environment["YGMUSIC_PASSWORD"],
              let baseURL = Credentials.normalize(server: server)
        else { return nil }
        return Credentials(baseURL: baseURL, username: username, password: password)
    }

    /// Scheda da mostrare all'avvio: `home`, `search` o `library`.
    static var initialTab: AppTab? {
        switch ProcessInfo.processInfo.environment["YGMUSIC_TAB"] {
        case "search": return .search
        case "library": return .library
        case "home": return .home
        default: return nil
        }
    }

    /// Pagina da aprire subito, per poterla ispezionare senza navigare a mano.
    /// Formato: `album:<id>`, `artist:<id>`, `playlist:<id>`, `genre:<nome>`, `liked`, `settings`.
    static var initialRoute: Route? {
        guard let raw = ProcessInfo.processInfo.environment["YGMUSIC_ROUTE"] else { return nil }
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts.first {
        case "album" where parts.count == 2: return .album(id: parts[1], title: "")
        case "artist" where parts.count == 2: return .artist(id: parts[1], name: "")
        case "playlist" where parts.count == 2: return .playlist(id: parts[1], name: "")
        case "genre" where parts.count == 2: return .genre(name: parts[1])
        case "liked": return .likedSongs
        case "settings": return .settings
        case "stats": return .listeningStats
        case "recent": return .recentlyPlayed
        case "downloads": return .downloads
        case "news": return .whatsNew
        default: return nil
        }
    }

    /// Album da mettere subito in riproduzione, per ispezionare mini player e Now Playing.
    /// Formato: `<idAlbum>` oppure `<idAlbum>:full` per aprire anche la schermata intera.
    static var autoplayAlbum: (id: String, openFullScreen: Bool)? {
        guard let raw = ProcessInfo.processInfo.environment["YGMUSIC_PLAY"] else { return nil }
        let parts = raw.split(separator: ":").map(String.init)
        guard let id = parts.first else { return nil }
        return (id, parts.count > 1 && parts[1] == "full")
    }

    /// Album da scaricare all'avvio, per provare la modalità non in linea.
    static var albumToDownload: String? {
        ProcessInfo.processInfo.environment["YGMUSIC_DOWNLOAD"]
    }

    /// Elemento di interfaccia da aprire all'avvio: `menu`, `create`, `search`.
    static var initialOverlay: String? {
        ProcessInfo.processInfo.environment["YGMUSIC_UI"]
    }

    /// Apre il testo a pagina intera.
    static var opensLyrics: Bool {
        ProcessInfo.processInfo.environment["YGMUSIC_LYRICS"] == "1"
    }

    /// Apre la schermata Nome e dettagli della playlist aperta.
    static var opensDetails: Bool {
        ProcessInfo.processInfo.environment["YGMUSIC_DETAILS"] == "1"
    }

    /// Apre il menu contestuale del primo album della Home.
    static var opensCollectionMenu: Bool {
        ProcessInfo.processInfo.environment["YGMUSIC_HOLD"] == "1"
    }

    /// Apre la tendina del più nella libreria.
    static var opensCreateSheet: Bool {
        ProcessInfo.processInfo.environment["YGMUSIC_CREATE"] == "1"
    }

    /// Apre il menu contestuale del primo brano, per verificarne l'aspetto.
    static var opensSongMenu: Bool {
        ProcessInfo.processInfo.environment["YGMUSIC_SONGMENU"] == "1"
    }

    /// Scorre in fondo alla riproduzione, per ispezionare le schede sotto.
    static var scrollsToBottom: Bool {
        ProcessInfo.processInfo.environment["YGMUSIC_SCROLL"] == "1"
    }

    /// Apre subito la ricerca dentro la pagina aperta.
    static var opensFind: Bool {
        ProcessInfo.processInfo.environment["YGMUSIC_FIND"] == "1"
    }

    /// Tema da usare all'avvio, senza cambiare quello scelto: `YGMUSIC_THEME=<id>`
    /// di un tema incluso, oppure il percorso di un file `.json`.
    static var theme: String? {
        ProcessInfo.processInfo.environment["YGMUSIC_THEME"]
    }

    /// Apre subito la coda sopra la riproduzione.
    static var opensQueue: Bool {
        ProcessInfo.processInfo.environment["YGMUSIC_QUEUE"] == "1"
    }
}
#endif
