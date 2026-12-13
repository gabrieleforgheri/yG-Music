# yG Music per iPhone e Mac

App nativa (SwiftUI) di **yG Music** per iPhone e Mac. yG Music è un progetto a sé: usa
[Ruscello](https://github.com/gabrieleforgheri/ruscello) come server, ma i due sono prodotti
separati, e Ruscello funziona anche con qualsiasi altra app Subsonic. La versione web di
yG Music sta nel repository di Ruscello (`app/`).

Con un server Ruscello l'app ha tutte le funzioni di yG Music e si accede con l'account
yrb4g.com; con un server Navidrome resta un client Subsonic classico (indirizzo, utente e
password).

Nessun asset proprietario è incluso: icone da SF Symbols, tipografia
[Plus Jakarta Sans](https://github.com/tokotype/PlusJakartaSans) (licenza SIL
OFL, in `Resources/Fonts`), icona e logo di yG (`ruscello/brand/`).

## Temi

Colori, carattere, misure e alcune varianti di impaginazione vengono dal tema
attivo, scelto in Impostazioni → Aspetto. Inclusi: **yG Music** (predefinito,
fondo `#121212` e verde `#1DB954`, come la webapp), **Ambra** (accento
ambra), **Chiaro** e **Notte**
(`Resources/Themes/theme-<id>.json`). "Importa tema…" legge un file JSON
dall'app File; "Esporta tema attuale" produce il file completo, da usare come
modello.

Ogni chiave è facoltativa: quelle mancanti prendono il valore predefinito,
quelle sconosciute sono ignorate, un valore sbagliato fa rifiutare il file con
un messaggio che nomina la chiave.

```json
{
  "name": "Il mio tema",
  "scheme": "dark",
  "font": "jakarta",
  "colors": { "accent": "#F5A524", "base": "#0F1115" },
  "metrics": { "artworkRadius": 6, "cardRadius": 10 },
  "layout": {
    "tabBar": "classic",
    "tabLabels": true,
    "playerBackground": "gradient",
    "home": "shelves",
    "rowArtwork": true,
    "artistShape": "circle"
  }
}
```

| Chiave | Valori |
| --- | --- |
| `scheme` | `dark`, `light` |
| `font` | `jakarta` (incluso), `system`, `rounded`, `serif`, `mono` |
| `colors.*` | `#RRGGBB` o `#RRGGBBAA`; i nomi sono quelli di `Theme.Color` (`base`, `surface`, `accent`, `textPrimary`, …) |
| `metrics.*` | punti; i raggi fra 0 e 40, le altre misure fra metà e una volta e mezza il predefinito |
| `layout.tabBar` | `classic` (barra a tutta larghezza), `floating` (capsula sospesa) |
| `layout.tabLabels` | `true`, `false` |
| `layout.playerBackground` | `gradient` (tinta della copertina), `blur` (copertina sfocata), `solid` (fondo della pagina) |
| `layout.home` | `shelves` (file che scorrono), `grid` (due colonne) |
| `layout.rowArtwork` | `true`, `false` (righe dei brani senza copertina) |
| `layout.artistShape` | `circle`, `rounded` |

Il codice è in `Sources/DesignSystem/ThemeSpec.swift`; `Theme.Color` e
`Theme.Metric` leggono dal tema attivo, quindi le viste non sanno da dove
arrivano i valori.

## Lingue

Italiano e inglese. L'app segue la lingua del dispositivo e si può cambiare da
Impostazioni di iOS → yG Music → Lingua. Con una lingua diversa dalle due si usa
l'inglese.

I testi in italiano nel codice fanno da chiave; le traduzioni stanno in
`Resources/en.lproj/Localizable.strings`. Dove il testo passa da `Text("…")`
SwiftUI traduce da sé, altrove si usa `t("…")` (vedi `Sources/DesignSystem/Localization.swift`).

## Requisiti

- iPhone con iOS 17 o successivo
- un server Ruscello o Navidrome raggiungibile (l'app parla il protocollo Subsonic 1.16.1)
- per compilare: macOS con Xcode 26 e `xcodegen` (`brew install xcodegen`)

## Compilare ed esportare l'IPA

```sh
./Scripts/build_ipa.sh          # build/yGMusic.ipa (Release, non firmato)
./Scripts/build_ipa.sh Debug    # variante con simboli di debug
```

Lo script rigenera il progetto Xcode, compila per `iphoneos` senza firma e
impacchetta `Payload/yG Music.app` in un archivio `.ipa`.

## Installare sull'iPhone

L'IPA non è firmato: la firma avviene al momento dell'installazione, con il tuo
Apple ID.

- **Sideloadly** — collega l'iPhone, trascina `build/yGMusic.ipa` nella finestra,
  inserisci il tuo Apple ID, premi Start.
- **AltStore** — `My Apps` → `+` → scegli `build/yGMusic.ipa`.

Con un Apple ID gratuito l'app scade dopo 7 giorni: AltStore la rinnova da solo
finché il computer con AltServer è acceso sulla stessa rete, altrimenti si
reinstalla a mano.

## Prove

Per provare l'app sull'iPhone collegato: `./Scripts/install_device.sh` (Debug,
firmata con l'Apple ID gratuito, poi aperta).

Le prove si eseguono sull'iPhone collegato al Mac, mai sul simulatore:
`./Scripts/test_device.sh` (tutte le prove unitarie) o
`./Scripts/test_device.sh YGMusicTests/QueueOrderingTests`. Firma con l'Apple ID
gratuito solo per la prova (`YGMUSIC_TEAM`, `YGMUSIC_DEVICE` per cambiarli).

Due prove d'interfaccia coprono i comandi in fondo al lettore, nate da un
difetto per cui il selettore dell'uscita audio apriva la pagina dell'artista:

```sh
TEST_RUNNER_YGMUSIC_SERVER=... TEST_RUNNER_YGMUSIC_USER=... \
TEST_RUNNER_YGMUSIC_PASSWORD=... TEST_RUNNER_YGMUSIC_PLAY=<idAlbum>:full \
xcodebuild test -project YGMusic.xcodeproj -scheme YGMusic \
  -sdk iphonesimulator -destination 'id=<simulatore>' -only-testing:YGMusicUITests
```

Il prefisso `TEST_RUNNER_` serve perché Xcode propaga solo quelle variabili al
processo di prova dentro il simulatore. `TEST_RUNNER_YGMUSIC_ALBUM` indica un
album del server con almeno un brano.

Le prove coprono: tocco su un brano in lista, comandi in fondo al lettore,
play/pausa nella barra compatta, sorgente toccabile, ordine della coda manuale
rispetto alla sorgente mescolata, sincronizzazione dei testi.

### Numero di build

`MARKETING_VERSION` è la versione mostrata (1.2); `CURRENT_PROJECT_VERSION` è
la build, da alzare a ogni IPA consegnato: AltStore rifiuta un pacchetto con
versione e build già installate. Le correzioni dentro una stessa versione
alzano solo la build.

## Struttura

```
Sources/
  App/           avvio, sessione, struttura a schede, navigazione
  DesignSystem/  temi, colori, metriche, tipografia
  Networking/    client Subsonic, credenziali nel portachiavi, qualità audio
  Models/        libreria, mix generati in locale, download offline
  Player/        motore audio, coda, mini player
  Components/    copertine, righe, card, menu contestuali
  Features/      una cartella per sezione dell'app
Resources/       Info.plist, privacy manifest, catalogo asset, font, temi inclusi
Scripts/         build_ipa.sh
```

## Cosa fa

- **Home** — accessi rapidi, mix generati dalla tua libreria, ascoltati di
  recente, artisti preferiti, aggiunti di recente, scaffali per genere
- **Cerca** — ricerca a digitazione con risultato principale e filtri per tipo,
  generi da sfogliare, ricerche recenti
- **La tua libreria** — filtri, ordinamento, lista o griglia, creazione playlist
- **Playlist** — copertina caricabile dalle proprie foto, riordino dei brani, aggiunta per ricerca, ordinamento, nome e
  descrizione, ricerca interna tirando giù la pagina
- **Album, Artista, Playlist, Genere** — intestazioni con tinta presa dalla
  copertina, liste tracce, discografia, biografia, artisti simili
- **Riproduzione** — coda riordinabile, shuffle, ripetizione, testi
  sincronizzati, controlli da schermata di blocco, riproduzione in background,
  AirPlay
- **Ripresa** — chiudendo l'app la sessione viene registrata: al riavvio il
  mini player riappare con lo stesso brano, in pausa, nel punto in cui era
- **Offline** — scaricamento di album, playlist e preferiti, con copertine e
  dati salvati accanto ai file: senza server l'app parte lo stesso e mostra solo
  quello che è già sul telefono

## Copertina delle playlist

Il protocollo Subsonic non prevede il caricamento di un'immagine per una
playlist. Navidrome lo espone sulla propria API, con un'autenticazione diversa:
`POST /api/playlist/<id>/image`, immagine nel campo `image` di un modulo,
sessione aperta da `POST /auth/login`. È l'unica cosa per cui l'app esce dal
protocollo Subsonic (vedi `Sources/Networking/NavidromeClient.swift`).

## Sezioni adattate

Podcast, DJ, Blend e radio algoritmica non hanno un corrispettivo in una
libreria personale. Al loro posto, nelle stesse posizioni dell'originale:

- **Fatti per te** — mix costruiti sui generi più presenti in libreria e sugli
  artisti seguiti, rigenerabili e salvabili come playlist vere
- **Radio** — coda costruita con `sonicSimilarity` di Navidrome, dal menu di un
  brano o di un artista

## Sviluppo

`Scripts/build_ipa.sh` genera il progetto Xcode, che non è versionato.
Per lavorarci da Xcode: `xcodegen generate && open YGMusic.xcodeproj`.

In build di Debug l'app può accedere da sola leggendo le credenziali
dall'ambiente di lancio, e aprire direttamente una pagina:

| Variabile | Effetto |
| --- | --- |
| `YGMUSIC_SERVER`, `YGMUSIC_USER`, `YGMUSIC_PASSWORD` | accesso automatico |
| `YGMUSIC_TAB` | `home`, `search`, `library` |
| `YGMUSIC_ROUTE` | `album:<id>`, `artist:<id>`, `playlist:<id>`, `genre:<nome>`, `liked`, `settings` |
| `YGMUSIC_PLAY` | `<idAlbum>` oppure `<idAlbum>:full` |
| `YGMUSIC_QUEUE` | `1` per aprire subito la coda |
| `YGMUSIC_UI` | `menu`, `create`, `search` |
| `YGMUSIC_DOWNLOAD` | `<idAlbum>` da scaricare all'avvio, per provare la modalità non in linea |
| `YGMUSIC_THEME` | `<id>` di un tema incluso, o percorso di un file `.json` del Mac, senza cambiare quello scelto |

Questi agganci sono racchiusi in `#if DEBUG` e non finiscono nella build
Release: verificabile con `strings` sul binario impacchettato.

Le credenziali di sviluppo vanno in `DevConfig.local.json`, ignorato da git.

## Gesti con tocchi veri

Il mouse del simulatore e XCUITest producono tracciati dritti e mai annullati:
parecchi difetti dei gesti (righe che restavano spostate, liste che non
scorrevano sopra i brani, ritorno dal bordo che falliva) si vedevano solo sul
telefono. `Scripts/finger.py` invia tocchi con un tracciato qualsiasi tramite
[baguette](https://github.com/tddworks/baguette) (`brew install baguette`), e
`Scripts/gesture_check.sh` ripete i casi critici salvando le schermate in
`build/gestures/`. `Scripts/uitest.sh` esegue le prove XCUITest con credenziali
e identificativi presi da `DevConfig.local.json` e dal server.

Regola imparata: dentro uno `ScrollView`, un `DragGesture` su una riga deve
avere `minimumDistance` maggiore di quella dello scorrimento (~10 punti), o
parte per primo e blocca lo scorrimento sotto un dito vero; e lo stato del
trascinamento va in un `@GestureState`, che si azzera anche quando il tocco è
annullato. Vedi `Sources/Components/RowSwipe.swift` e `AxisDrag.swift`.

Seconda regola imparata: `.transaction { $0.disablesAnimations = true }` senza
`value:` spegne le animazioni di **tutto** il sottoalbero, non solo della
presentazione a cui era destinato. Messo alla radice delle pagine (tramite
`slideUpSheet`) toglieva la transizione a ogni spinta programmatica dello
stack di navigazione. Usare sempre `.transaction(value:)`.

## Crediti

yG Music nasce da **Navify**, il client Navidrome per iPhone di
**Federico Buffagni** ([@fredric27](https://github.com/fredric27)). La base dell'app è sua e
i suoi commit restano nella storia di questo repository con il suo nome. Da lì yG Music è
diventato un progetto separato, con il suo accordo ("Powered by Navify").
