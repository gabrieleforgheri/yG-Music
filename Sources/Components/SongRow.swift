import SwiftUI

/// Le righe di una pagina con i consigli dello Smart Shuffle in mezzo, uno ogni `every`
/// (`interleave` della webapp).
enum PickRow {
    case track(Int, Song)
    case pick(Song)

    static func interleave(_ tracks: [Song], _ picks: [Song], every: Int = 3) -> [PickRow] {
        var out: [PickRow] = []
        for (index, song) in tracks.enumerated() {
            out.append(.track(index, song))
            if (index + 1) % every == 0, picks.indices.contains(index / every) { out.append(.pick(picks[index / every])) }
        }
        return out
    }

    /// I generi più comuni fra i brani, per i chip: solo da `min` brani in su, al più `max`.
    static func topGenres(_ songs: [Song], min: Int, max: Int) -> [String] {
        guard songs.count >= min else { return [] }
        let count = Dictionary(songs.compactMap(\.genre).filter { !$0.isEmpty }.map { ($0, 1) }, uniquingKeysWith: +)
        return count.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(max).map(\.key)
    }
}

/// Riga di un brano. Il contesto decide cosa compare a sinistra:
/// nella lista tracce di un album non c'è nulla (né numero né copertina),
/// nei "Popolari" di un artista c'è la posizione più la copertina,
/// altrove la copertina.
struct SongRow: View {

    enum Style: Equatable {
        /// Lista tracce di un album: solo titolo e artista, allineati al margine.
        case plain
        /// Popolari di un artista: numero di posizione e copertina.
        case ranked(Int)
        /// Playlist, preferiti, risultati di ricerca: copertina a sinistra.
        case artwork
        /// Coda di riproduzione: copertina, e maniglia di riordino dal contenitore.
        case queue
    }

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var session: AppSession
    @ObservedObject private var hidden = HiddenStore.shared

    let song: Song
    /// Il lettore lo salterebbe: espliciti spenti per l'account, o nascosto in questa lista.
    private var isSkipped: Bool {
        (session.me?.explicit == false && song.isExplicit) || hidden.isHidden(in: listId, songId: song.id)
    }
    var style: Style = .artwork
    /// Vero quando la riga è il brano in riproduzione: titolo d'accento e indicatore.
    var isCurrent: Bool = false
    var showsMenu: Bool = true
    /// Mostra il segno di salvataggio a destra, come nelle liste di un album.
    var showsSaveButton: Bool = false
    var onTap: () -> Void
    var onMenu: (() -> Void)? = nil
    /// Chiamata quando si tocca il segno di salvataggio su un brano già salvato.
    var onSavedTapped: ((Song) -> Void)? = nil
    /// Posizione nella lista, per le prove d'interfaccia.
    var index: Int? = nil
    /// Testo al posto di "artista • album", come gli ascolti nei Popolari.
    var secondaryOverride: String? = nil
    /// L'album o la playlist della riga: un brano nascosto lì compare in grigio.
    var listId: String? = nil
    /// Riga di un consiglio: "+" lo aggiunge, "−" (se c'è) non lo consiglia più.
    var onSuggestAdd: (() -> Void)? = nil
    var onSuggestRemove: (() -> Void)? = nil
    /// Sul Mac: la riga si seleziona con un clic e si suona col doppio clic.
    var select: SongSelect? = nil
    @ObservedObject private var selection = DesktopSelection.shared

    private var isSelected: Bool { select.map(selection.isOn) ?? false }

    /// Con più righe scelte il menu è quello comune, altrimenti quello della pagina.
    private func openMenu() {
        if let select, selection.opensBatchMenu(select) { return }
        onMenu?()
    }

    /// Il tema può togliere le copertine dalle liste: la riga diventa semplice.
    private var shownStyle: Style {
        style == .artwork && !Theme.layout.rowArtwork ? .plain : style
    }

    @Environment(\.desktopMainWidth) private var mainWidth
    @State private var isHovered = false

    var body: some View {
        if Platform.isDesktop, style != .queue { desktopRow } else { phoneRow }
    }

    /// Sul Mac: colonne come Spotify desktop (webapp `SongRow.svelte`, `.drow`).
    /// Il numero diventa play al passaggio del mouse, il tasto destro apre il menu.
    private var desktopRow: some View {
        let isPlayingHere = isCurrent && player.isPlaying
        return HStack(spacing: 12) {
            ZStack {
                if isHovered || isSelected {
                    Button {
                        if isCurrent { player.togglePlayPause() } else { onTap() }
                    } label: {
                        Image(systemName: isPlayingHere ? "pause.fill" : "play.fill")
                            .font(Typography.system(12))
                            .foregroundStyle(Theme.Color.textPrimary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.hand)
                } else if isPlayingHere {
                    PlayingIndicator()
                } else {
                    Text(desktopNumber)
                        .font(Typography.system(15))
                        .monospacedDigit()
                        .foregroundStyle(isCurrent ? Theme.Color.accent : Theme.Color.textSecondary)
                }
            }
            .frame(width: 32)

            HStack(spacing: 12) {
                if shownStyle != .plain { Artwork(coverArt: song.coverArt, size: 40, cornerRadius: 4) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .font(Typography.system(16))
                        .foregroundStyle(isCurrent ? Theme.Color.accent : Theme.Color.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        if downloads.isDownloaded(song) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(Typography.system(12))
                                .foregroundStyle(Theme.Color.accent)
                                .accessibilityLabel("Scaricato")
                        }
                        if onSuggestRemove != nil {
                            Image(systemName: "sparkle").font(Typography.system(9, .bold)).foregroundStyle(Theme.Color.accent)
                        }
                        if song.isExplicit {
                            Text("E")
                                .font(Typography.system(9, .bold))
                                .foregroundStyle(Theme.Color.base)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 2).fill(Theme.Color.textSecondary))
                        }
                        DesktopLinkText(text: song.artist ?? "", size: 13, color: Theme.Color.textSecondary) {
                            if let id = song.artistId { DesktopLayout.shared.open(.artist(id: id, name: song.artist ?? "")) }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // colonna centrale stretta (pannelli aperti su uno schermo piccolo): via l'album;
            // se lo stile è plain (es. AlbumView) l'album non è mostrato e non occupa spazio
            if mainWidth > 620, shownStyle != .plain || secondaryOverride != nil {
                Group {
                    if let secondaryOverride {
                        Text(secondaryOverride)
                            .font(Typography.system(14))
                            .monospacedDigit()
                            .foregroundStyle(Theme.Color.textSecondary)
                            .frame(width: 128, alignment: .trailing)
                    } else if let album = song.album, !album.isEmpty {
                        HStack(spacing: 0) {
                            DesktopLinkText(text: album, size: 14, color: Theme.Color.textSecondary) {
                                if let id = song.albumId { DesktopLayout.shared.open(.album(id: id, title: album)) }
                            }
                            Spacer(minLength: 0)
                        }
                        // come la griglia della webapp: titolo 4 parti, album 3; 250 = colonne fisse e margini
                        .frame(width: max(0, (mainWidth - 250) * 3 / 7))
                    }
                }
            }

            if let onSuggestAdd {
                desktopIcon("plus.circle", help: "Aggiungi", shown: true, action: onSuggestAdd)
            } else {
                SaveToggleButton(
                    isSaved: library.isLiked(song),
                    size: 16,
                    onSave: { library.toggleLike(song: song) },
                    onOpenSaved: { onSavedTapped?(song) }
                )
                .frame(width: 32, height: 32)
                .opacity(isHovered || library.isLiked(song) ? 1 : 0)
            }

            Text(song.duration.map { DesktopPlayerBar.clock(Double($0)) } ?? "")
                .font(Typography.system(14))
                .monospacedDigit()
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: 52, alignment: .trailing)

            if onSuggestAdd != nil {
                desktopIcon("minus.circle", help: "Togli dai consigli", shown: onSuggestRemove != nil) { onSuggestRemove?() }
            } else {
                desktopIcon("ellipsis", help: "Altre opzioni", shown: (isHovered || isSelected) && showsMenu, action: openMenu)
            }
        }
        .frame(height: 56)
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(isSelected ? 0.15 : isHovered ? 0.07 : 0)))
        // le pagine danno alla lista il margine del telefono: la riga evidenziata lo riprende in parte
        .padding(.horizontal, -8)
        .opacity(isSkipped ? 0.4 : 1)
        .contentShape(Rectangle())
        .desktopCursor(.hand)
        .onTapGesture {
            if let select { if selection.click(select, menu: onMenu) { onTap() } } else { onTap() }
        }
        .onHover { isHovered = $0 }
        .onRightClick { if showsMenu { openMenu() } }
        .songDrag(select)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(index.map { "song.row.\($0)" } ?? "song.row")
    }

    /// Il numero nella prima colonna: la posizione nei Popolari, altrimenti quella nella lista.
    private var desktopNumber: String {
        if case .ranked(let position) = style { return "\(position)" }
        return index.map { "\($0 + 1)" } ?? ""
    }

    private func desktopIcon(_ symbol: String, help: String, shown: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.system(16))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
        .opacity(shown ? 1 : 0)
        .disabled(!shown)
        .help(t(help))
    }

    private var phoneRow: some View {
        HStack(spacing: shownStyle == .plain ? 0 : 12) {
            leading

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    // Nelle liste senza copertina l'indicatore va davanti al titolo,
                    // come nell'originale.
                    if isCurrent, player.isPlaying, shownStyle == .plain {
                        PlayingIndicator()
                    }
                    Text(song.title)
                        .font(Typography.rowTitle)
                        .foregroundStyle(isCurrent ? Theme.Color.accent : Theme.Color.textPrimary)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    // Piccoli segni d'accento: brano scaricato e brano fra i preferiti,
                    // così si riconoscono a colpo d'occhio dentro una lista.
                    if downloads.isDownloaded(song) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(Typography.system(12))
                            .foregroundStyle(Theme.Color.accent)
                            .accessibilityLabel("Scaricato")
                    }
                    if library.isLiked(song), !showsSaveButton {
                        Image(systemName: "heart.fill")
                            .font(Typography.system(11))
                            .foregroundStyle(Theme.Color.accent)
                            .accessibilityLabel("Fra i tuoi preferiti")
                    }
                    Text(secondaryLine)
                        .font(Typography.subtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if let onSuggestAdd {
                if let onSuggestRemove {
                    suggestButton("minus.circle", label: "Non consigliare più", action: onSuggestRemove)
                }
                suggestButton("plus.circle", label: "Aggiungi alla playlist", action: onSuggestAdd)
            } else if showsSaveButton {
                SaveToggleButton(
                    isSaved: library.isLiked(song),
                    size: 21,
                    onSave: { library.toggleLike(song: song) },
                    // Un brano già salvato apre l'elenco delle playlist che lo contengono.
                    onOpenSaved: { onSavedTapped?(song) }
                )
            }

            if showsMenu, onSuggestAdd == nil {
                Button {
                    onMenu?()
                } label: {
                    Image(systemName: "ellipsis")
                        .font(Typography.system(15))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hand)
                .accessibilityLabel("Altre opzioni per \(song.title)")
            }
        }
        .padding(.vertical, verticalPadding)
        .opacity(isSkipped ? 0.4 : 1)
        .contentShape(Rectangle())
        .desktopCursor(.hand)
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(index.map { "song.row.\($0)" } ?? "song.row")
    }

    private func suggestButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.system(21))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: 34, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hand)
        .accessibilityLabel(t(label))
    }

    /// Le righe con la posizione stanno più strette: nella pagina artista
    /// altrimenti le copertine risultano troppo distanziate.
    private var verticalPadding: CGFloat {
        switch shownStyle {
        case .plain: return 7
        case .ranked: return 4
        case .artwork, .queue: return Theme.Metric.rowVerticalPadding
        }
    }

    @ViewBuilder
    private var leading: some View {
        switch shownStyle {
        case .plain:
            EmptyView()
        case .ranked(let position):
            HStack(spacing: 10) {
                Text("\(position)")
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(width: 14, alignment: .center)
                    .monospacedDigit()
                Artwork(coverArt: song.coverArt, size: 40)
            }
        case .artwork, .queue:
            Artwork(coverArt: song.coverArt, size: Theme.Metric.rowArtwork)
        }
    }

    /// Sotto il titolo: l'artista, e nelle liste miste anche l'album.
    private var secondaryLine: String {
        if let secondaryOverride { return secondaryOverride }
        let artist = song.artist ?? ""
        switch shownStyle {
        case .plain, .queue:
            return artist
        case .ranked, .artwork:
            guard let album = song.album, !album.isEmpty, album != song.title else { return artist }
            return artist.isEmpty ? album : "\(artist) • \(album)"
        }
    }
}

/// Le tre barrette animate che segnano il brano in riproduzione.
struct PlayingIndicator: View {

    @State private var phase: CGFloat = 0

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(Theme.Color.accent)
                    .frame(width: 2.5, height: height(for: index))
            }
        }
        .frame(width: 14, height: 14, alignment: .bottom)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
        .accessibilityHidden(true)
    }

    private func height(for index: Int) -> CGFloat {
        // Sfasate fra loro, così non pulsano all'unisono.
        let bases: [CGFloat] = [4, 12, 7]
        let peaks: [CGFloat] = [13, 5, 14]
        return bases[index] + (peaks[index] - bases[index]) * phase
    }
}
