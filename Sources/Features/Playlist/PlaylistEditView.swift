import SwiftUI

/// Schermata di modifica di una playlist: si trascina per riordinare,
/// si tocca il meno per togliere, si conferma con Fine.
///
/// Subsonic non ha un comando di riordino, quindi le modifiche vengono
/// applicate in blocco alla conferma: la playlist viene svuotata e riscritta
/// nell'ordine scelto in una sola richiesta.
struct PlaylistEditView: View {

    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss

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
        NavigationStack {
            ZStack {
                Theme.Color.base.ignoresSafeArea()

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
                        draft.remove(atOffsets: offsets)
                    }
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
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Annulla") { dismiss() }
                        .font(Typography.button)
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fine") { save() }
                        .font(Typography.button)
                        .foregroundStyle(Theme.Color.accent)
                        .disabled(isSaving)
                }
            }
            .toolbarBackground(Theme.Color.base, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .onAppear { draft = tracks }
        .alert("Non è stato possibile salvare", isPresented: .constant(errorMessage != nil)) {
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

/// Foglio "Nome e dettagli": rinomina la playlist e ne cambia la descrizione.
struct PlaylistDetailsSheet: View {

    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss

    let playlistId: String
    let name: String
    let comment: String
    let onFinish: () async -> Void

    @State private var draftName = ""
    @State private var draftComment = ""
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.Color.base.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 22) {
                    field(label: "Nome", text: $draftName, placeholder: "Nome della playlist")
                    field(label: "Descrizione", text: $draftComment, placeholder: "Aggiungi una descrizione")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Theme.Metric.screenPadding)
                .padding(.top, 24)
            }
            .navigationTitle("Nome e dettagli")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Annulla") { dismiss() }
                        .font(Typography.button)
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Salva") { save() }
                        .font(Typography.button)
                        .foregroundStyle(Theme.Color.accent)
                        .disabled(isSaving || draftName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .toolbarBackground(Theme.Color.base, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .presentationDetents([.medium])
        .presentationBackground(Theme.Color.base)
        .onAppear {
            draftName = name
            draftComment = comment
        }
    }

    private func field(label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(Typography.cardTitle)
                .foregroundStyle(Theme.Color.textSecondary)
            TextField("", text: text, prompt: Text(placeholder).foregroundStyle(Theme.Color.textTertiary))
                .font(Typography.rowTitle)
                .foregroundStyle(Theme.Color.textPrimary)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.Color.field))
        }
    }

    private func save() {
        guard let client = session.client else { return }
        let chosenName = draftName.trimmingCharacters(in: .whitespaces)
        guard !chosenName.isEmpty else { return }

        isSaving = true
        Task {
            try? await client.renamePlaylist(playlistId, to: chosenName, comment: draftComment)
            await onFinish()
            isSaving = false
            dismiss()
        }
    }
}

/// Foglio "Aggiungi": cerca nella libreria e aggiunge brani alla playlist.
struct AddSongsSheet: View {

    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss

    let playlistId: String
    let onFinish: () async -> Void

    @State private var query = ""
    @State private var songs: [Song] = []
    @State private var added: Set<String> = []
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.Color.base.ignoresSafeArea()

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
            .navigationTitle("Aggiungi alla playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fine") {
                        Task {
                            await onFinish()
                            dismiss()
                        }
                    }
                    .font(Typography.button)
                    .foregroundStyle(Theme.Color.textPrimary)
                }
            }
            .toolbarBackground(Theme.Color.base, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .presentationBackground(Theme.Color.base)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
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
                    .font(.system(size: 24))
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
