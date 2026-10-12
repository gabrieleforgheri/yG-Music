import PhotosUI
import SwiftUI

/// Schermata di modifica di una playlist: si trascina per riordinare,
/// si tocca il meno per togliere, si conferma con Fine.
///
/// Subsonic non ha un comando di riordino, quindi le modifiche vengono
/// applicate in blocco alla conferma: la playlist viene svuotata e riscritta
/// nell'ordine scelto in una sola richiesta.
struct PlaylistEditView: View {

    @EnvironmentObject private var session: AppSession
    @Environment(\.sheetDismiss) private var dismiss

    let playlistId: String
    let name: String
    let tracks: [Song]
    let onFinish: () async -> Void

    @State private var draft: [Song] = []
    @State private var isSaving = false
    @State private var errorMessage: String?

    /// Vero quando ordine o contenuto sono cambiati rispetto alla playlist salvata.
    private var hasChanges: Bool {
        draft.map(\.id) != tracks.map(\.id)
    }

    var body: some View {
        VStack(spacing: 0) {
            sheetHeader(
                title: name,
                leading: "Annulla",
                trailing: "Fine",
                trailingEnabled: !isSaving,
                onLeading: { dismiss() },
                onTrailing: {
                    Haptics.impact()
                    save()
                }
            )

            ZStack {
                Theme.Color.sheet.ignoresSafeArea()

                List {
                    ForEach(draft) { song in
                        HStack(spacing: 12) {
                            Artwork(coverArt: song.coverArt, size: Theme.Metric.rowArtwork)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.title)
                                    .font(Typography.rowTitle)
                                    .foregroundStyle(Theme.Color.textPrimary)
                                    .lineLimit(1)
                                Text(song.artist ?? "")
                                    .font(Typography.subtitle)
                                    .foregroundStyle(Theme.Color.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 6)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(
                            top: 0,
                            leading: Theme.Metric.screenPadding,
                            bottom: 0,
                            trailing: Theme.Metric.screenPadding
                        ))
                    }
                    .onMove { source, destination in
                        draft.move(fromOffsets: source, toOffset: destination)
                    }
                    .onDelete { offsets in
                        Haptics.impact()
                        draft.remove(atOffsets: offsets)
                    }
                    .background(ReorderFeedback().frame(width: 0, height: 0))
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, .constant(.active))

                if draft.isEmpty {
                    EmptyStateView(
                        symbol: "music.note.list",
                        title: "Nessun brano",
                        message: "Confermando, la playlist resterà vuota."
                    )
                }

                if isSaving {
                    Color.black.opacity(0.4).ignoresSafeArea()
                    ProgressView().tint(Theme.Color.textPrimary)
                }
            }
        }
        .background(Theme.Color.sheet)
        .onAppear { draft = tracks }
        .appAlert("Non è stato possibile salvare", isPresented: .constant(errorMessage != nil)) {
            Button("Chiudi") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func save() {
        guard hasChanges else {
            dismiss()
            return
        }
        guard let client = session.client else { return }

        isSaving = true
        Task {
            do {
                try await client.reorderPlaylist(
                    playlistId,
                    songIds: draft.map(\.id),
                    previousCount: tracks.count
                )
                await onFinish()
                isSaving = false
                dismiss()
            } catch {
                isSaving = false
                errorMessage = (error as? SubsonicError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

/// Foglio "Nome e dettagli": rinomina la playlist, ne cambia la descrizione,
/// la rende privata o la elimina. Arriva dal basso come nell'originale.
struct PlaylistDetailsSheet: View {

    @EnvironmentObject private var session: AppSession
    @Environment(\.sheetDismiss) private var dismiss

    let playlistId: String
    let name: String
    let comment: String
    let coverArt: String?
    let isPublic: Bool
    /// Vero se la playlist ha già una copertina caricata a mano.
    let hasCustomCover: Bool
    let onDelete: () async -> Void
    let onFinish: () async -> Void

    @State private var draftName = ""
    @State private var draftComment = ""
    @State private var draftPublic = false
    @State private var isSaving = false
    @State private var isConfirmingDelete = false
    @StateObject private var cover = CoverPicker()
    @State private var errorMessage: String?
    /// Vero quando si è chiesto di tornare alla copertina automatica.
    @State private var isRemovingCover = false

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                header

                HStack(alignment: .top, spacing: 14) {
                    PhotosPicker(selection: $cover.selection, matching: .images) {
                        ZStack {
                            if let data = cover.preparedData, let image = UIImage(data: data) {
                                Image(uiImage: image)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 108, height: 108)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.artworkRadius, style: .continuous))
                            } else {
                                // Niente `.transaction` senza animazione qui: toglieva
                                // la copertina dalla salita della tendina, e appariva
                                // ferma al suo posto finale mentre il resto saliva.
                                Artwork(coverArt: coverArt, size: 108, placeholderSymbol: "music.note.list")
                            }

                            // Una velatura con la matita segnala che si può cambiare.
                            RoundedRectangle(cornerRadius: Theme.Metric.artworkRadius, style: .continuous)
                                .fill(Color.black.opacity(0.45))
                                .frame(width: 108, height: 108)
                            if cover.isPreparing {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "pencil")
                                    .font(Typography.system(24))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    .buttonStyle(.hand)
                    .accessibilityLabel("Cambia la copertina")

                    VStack(spacing: 10) {
                        field(text: $draftName, placeholder: "Nome della playlist", height: 44)
                        field(text: $draftComment, placeholder: "Aggiungi una descrizione", height: 74)
                    }
                }
                .padding(.horizontal, Theme.Metric.screenPadding)
                .padding(.top, 18)
                .padding(.bottom, 22)

                // Compare solo se c'è una copertina da togliere, propria o appena scelta.
                // Ruscello non sa togliere una copertina caricata: lì si scarta solo quella appena scelta
                if (hasCustomCover && session.navidrome != nil) || cover.preparedData != nil {
                    ActionRow(symbol: "photo.badge.arrow.down", title: "Torna alla copertina automatica") {
                        removeCover()
                    }
                }

                ActionRow(
                    symbol: draftPublic ? "lock" : "lock.open",
                    title: draftPublic ? t("Rendi privata") : t("Rendi pubblica")
                ) {
                    draftPublic.toggle()
                }

                ActionRow(symbol: "trash", title: "Elimina playlist") {
                    isConfirmingDelete = true
                }

                Spacer(minLength: 0)
            }

            if isSaving {
                Color.black.opacity(0.35).ignoresSafeArea()
                ProgressView().tint(Theme.Color.textPrimary)
            }
        }
        .onAppear {
            draftName = name
            draftComment = comment
            draftPublic = isPublic
        }
        .appAlert("Non è stato possibile caricare la copertina.", isPresented: .constant(errorMessage != nil)) {
            Button("Chiudi") { errorMessage = nil }
        }
        .appAlert("Eliminare la playlist?", isPresented: $isConfirmingDelete) {
            Button("Annulla", role: .cancel) {}
            Button("Elimina", role: .destructive) {
                Task {
                    dismiss()
                    await onDelete()
                }
            }
        } message: {
            Text("L'operazione non si può annullare.")
        }
    }

    private var header: some View {
        HStack {
            Button("Annulla") { dismiss() }
                .font(Typography.system(15))
                .foregroundStyle(Theme.Color.textPrimary)

            Spacer()

            Text("Nome e dettagli")
                .font(Typography.system(16, .bold))
                .foregroundStyle(Theme.Color.textPrimary)

            Spacer()

            Button("Salva") { save() }
                .font(Typography.system(15, .bold))
                .foregroundStyle(Theme.Color.accent)
                .disabled(isSaving || draftName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.top, 14)
    }

    private func field(text: Binding<String>, placeholder: String, height: CGFloat) -> some View {
        TextField("", text: text, prompt: Text(t(placeholder)).foregroundStyle(Theme.Color.textTertiary), axis: .vertical)
            .font(Typography.rowTitle)
            .foregroundStyle(Theme.Color.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(height: height, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.Color.field))
    }

    /// Torna al mosaico costruito dal server dalle copertine dei brani.
    private func removeCover() {
        if cover.preparedData != nil {
            // Basta scartare la scelta appena fatta.
            cover.reset()
            Haptics.tap()
            return
        }

        isRemovingCover = true
        isSaving = true
        Task {
            do {
                try await session.navidrome?.removePlaylistImage(playlistId: playlistId)
                Haptics.success()
                await onFinish()
                isSaving = false
                dismiss()
            } catch {
                Haptics.warning()
                errorMessage = t("Non è stato possibile rimuovere la copertina.")
                isSaving = false
                isRemovingCover = false
            }
        }
    }

    private func save() {
        guard let client = session.client else { return }
        let chosenName = draftName.trimmingCharacters(in: .whitespaces)
        guard !chosenName.isEmpty else { return }

        isSaving = true
        Task {
            try? await client.renamePlaylist(
                playlistId,
                to: chosenName,
                comment: draftComment,
                isPublic: draftPublic
            )

            // La copertina passa dall'API nativa: Subsonic non la prevede.
            if let data = cover.preparedData {
                do {
                    if let ruscello = session.ruscello {
                        struct Reply: Decodable { let coverArt: String? }
                        _ = try await ruscello.upload("playlist/\(playlistId)/copertina", data: data, contentType: "image/jpeg", as: Reply.self)
                    } else {
                        try await session.navidrome?.uploadPlaylistImage(data, playlistId: playlistId)
                    }
                    Haptics.success()
                } catch {
                    Haptics.warning()
                    errorMessage = t("Non è stato possibile caricare la copertina.")
                    isSaving = false
                    return
                }
            }

            await onFinish()
            isSaving = false
            dismiss()
        }
    }
}

/// Foglio "Aggiungi": cerca nella libreria e aggiunge brani alla playlist.
struct AddSongsSheet: View {

    @EnvironmentObject private var session: AppSession
    @Environment(\.sheetDismiss) private var dismiss

    let playlistId: String
    let onFinish: () async -> Void

    @State private var query = ""
    @State private var songs: [Song] = []
    @State private var added: Set<String> = []
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            sheetHeader(
                title: t("Aggiungi alla playlist"),
                leading: nil,
                trailing: "Fine",
                trailingEnabled: true,
                onLeading: {},
                onTrailing: {
                    Task {
                        await onFinish()
                        dismiss()
                    }
                }
            )

            ZStack {
                Theme.Color.sheet.ignoresSafeArea()

                VStack(spacing: 12) {
                    searchField

                    if isSearching && songs.isEmpty {
                        ProgressView().tint(Theme.Color.textSecondary).padding(.top, 40)
                        Spacer()
                    } else if songs.isEmpty {
                        EmptyStateView(
                            symbol: "magnifyingglass",
                            title: query.isEmpty ? "Cerca i brani da aggiungere" : "Nessun risultato",
                            message: query.isEmpty ? "Scrivi il titolo di un brano o il nome di un artista." : nil
                        )
                        .padding(.top, 50)
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(songs) { song in
                                    row(for: song)
                                }
                            }
                            .padding(.bottom, 24)
                        }
                    }
                }
                .padding(.top, 8)
            }
        }
        .background(Theme.Color.sheet)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(Typography.system(16, .semibold))
                .foregroundStyle(Theme.Color.textSecondary)
            TextField(
                "",
                text: $query,
                prompt: Text("Cerca un brano").foregroundStyle(Theme.Color.textTertiary)
            )
            .font(Typography.rowTitle)
            .foregroundStyle(Theme.Color.textPrimary)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onChange(of: query) { _, text in scheduleSearch(text) }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.Color.field))
        .padding(.horizontal, Theme.Metric.screenPadding)
    }

    private func row(for song: Song) -> some View {
        HStack(spacing: 12) {
            Artwork(coverArt: song.coverArt, size: Theme.Metric.rowArtwork)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(Typography.rowTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                Text(song.artist ?? "")
                    .font(Typography.subtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)

            Button {
                add(song)
            } label: {
                Image(systemName: added.contains(song.id) ? "checkmark.circle.fill" : "plus.circle")
                    .font(Typography.system(24))
                    .foregroundStyle(added.contains(song.id) ? Theme.Color.accent : Theme.Color.textSecondary)
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(added.contains(song.id))
            .accessibilityLabel(added.contains(song.id) ? "Già aggiunto" : "Aggiungi \(song.title)")
        }
        .padding(.horizontal, Theme.Metric.screenPadding)
        .padding(.vertical, 6)
    }

    private func add(_ song: Song) {
        guard let client = session.client, !added.contains(song.id) else { return }
        added.insert(song.id)
        Task {
            do {
                try await client.addToPlaylist(playlistId, songIds: [song.id])
            } catch {
                added.remove(song.id)
            }
        }
    }

    private func scheduleSearch(_ text: String) {
        searchTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            songs = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, let client = session.client else { return }
            isSearching = true
            defer { isSearching = false }
            let result = try? await client.search(trimmed, artistCount: 0, albumCount: 0, songCount: 40)
            guard !Task.isCancelled else { return }
            songs = result?.songs ?? []
        }
    }
}

/// Intestazione delle tendine che hanno un'azione di conferma:
/// pulsante a sinistra, titolo al centro, conferma a destra.
private func sheetHeader(
    title: String,
    leading: String?,
    trailing: String,
    trailingEnabled: Bool,
    onLeading: @escaping () -> Void,
    onTrailing: @escaping () -> Void
) -> some View {
    HStack {
        if let leading {
            Button(t(leading), action: onLeading)
                .font(Typography.system(15))
                .foregroundStyle(Theme.Color.textPrimary)
        } else {
            Color.clear.frame(width: 60, height: 1)
        }

        Spacer()

        Text(title)
            .font(Typography.system(16, .bold))
            .foregroundStyle(Theme.Color.textPrimary)
            .lineLimit(1)

        Spacer()

        Button(t(trailing), action: onTrailing)
            .font(Typography.system(15, .bold))
            .foregroundStyle(Theme.Color.accent)
            .disabled(!trailingEnabled)
    }
    .padding(.horizontal, Theme.Metric.screenPadding)
    .padding(.top, 10)
    .padding(.bottom, 12)
}
