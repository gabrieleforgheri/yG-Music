import SwiftUI

/// Copertina a schermo intero, ingrandibile e trascinabile per chiudere.
struct ArtworkViewer: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss

    let coverArt: String?
    let tint: Color

    @State private var zoom: CGFloat = 1
    @State private var dragOffset: CGSize = .zero
    @State private var isVisible = false

    var body: some View {
        GeometryReader { proxy in
            // sul Mac lo schermo non è la finestra: la copertina sta dentro questa
            content(side: Platform.isDesktop ? max(120, min(proxy.size.width, proxy.size.height) - 96) : UIScreen.main.bounds.width - 24)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func content(side: CGFloat) -> some View {
        ZStack {
            // Un fondo tinto dalla copertina, come nel resto del lettore.
            LinearGradient(
                colors: [tint.opacity(0.55), Theme.Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .opacity(isVisible ? 1 : 0)

            image(side: side)
                .scaleEffect(zoom)
                .offset(dragOffset)
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            zoom = min(max(value, 1), 4)
                        }
                        .onEnded { _ in
                            withAnimation(Theme.Motion.sheet) { zoom = max(1, min(zoom, 4)) }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { value in
                            dragOffset = value.translation
                        }
                        .onEnded { value in
                            // A dimensione naturale il trascinamento chiude;
                            // ingrandita serve a spostarsi nell'immagine.
                            if zoom <= 1.05, abs(value.translation.height) > 90 {
                                close()
                            } else if zoom <= 1.05 {
                                withAnimation(Theme.Motion.sheet) { dragOffset = .zero }
                            }
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(Theme.Motion.sheet) {
                        zoom = zoom > 1.05 ? 1 : 2.5
                        dragOffset = .zero
                    }
                }

            VStack {
                HStack {
                    Button { close() } label: {
                        Image(systemName: "xmark")
                            .font(Typography.system(17, .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.black.opacity(0.35)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .accessibilityLabel("Chiudi")
                    Spacer()
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
        }
        .opacity(isVisible ? 1 : 0)
        .onAppear {
            withAnimation(.easeOut(duration: 0.22)) { isVisible = true }
        }
    }

    private func image(side: CGFloat) -> some View {
        Group {
            if let local = downloads.localArtworkURL(for: coverArt) ?? session.client?.coverArtURL(coverArt, size: 1200) {
                AsyncImage(url: local, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                    if case .success(let loaded) = phase {
                        loaded.resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Artwork(coverArt: coverArt, size: side, cornerRadius: 8)
                    }
                }
            } else {
                Artwork(coverArt: coverArt, size: side, cornerRadius: 8)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
    }

    private func close() {
        withAnimation(.easeIn(duration: 0.18)) { isVisible = false }
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            dismiss()
        }
    }
}

/// Dettagli tecnici del brano in riproduzione: formato, qualità, dimensione.
struct StreamInfoSheet: View {

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var downloads: DownloadManager

    let song: Song

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Text("Informazioni sul flusso")
                    .font(Typography.system(20, .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.top, 12)
                    .padding(.bottom, 14)

                ForEach(rows, id: \.label) { row in
                    HStack {
                        Text(t(row.label))
                            .font(Typography.rowTitle)
                            .foregroundStyle(Theme.Color.textPrimary)
                        Spacer(minLength: 12)
                        Text(row.value)
                            .font(Typography.subtitle)
                            .foregroundStyle(Theme.Color.textSecondary)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, Theme.Metric.screenPadding)
                    .padding(.vertical, 11)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private struct Row {
        let label: String
        let value: String
    }

    /// Solo i dati che il server fornisce davvero: il resto non si inventa.
    private var rows: [Row] {
        var result: [Row] = []

        if let suffix = song.suffix, !suffix.isEmpty {
            result.append(Row(label: "Formato", value: suffix.uppercased()))
        }
        if let bitRate = song.bitRate, bitRate > 0 {
            result.append(Row(label: "Bitrate del file", value: "\(bitRate) kbit/s"))
        }
        // Quello che arriva davvero dipende dalla qualità scelta.
        result.append(Row(label: "In riproduzione", value: playbackDescription))
        if let size = song.size, size > 0 {
            result.append(Row(
                label: "Dimensione",
                value: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
            ))
        }
        if let duration = song.duration, duration > 0 {
            result.append(Row(label: "Durata", value: Song.formatDuration(duration)))
        }
        if let type = song.contentType, !type.isEmpty {
            result.append(Row(label: "Tipo", value: type))
        }
        return result
    }

    private var playbackDescription: String {
        if downloads.isDownloaded(song) {
            return t("Dal file scaricato")
        }
        guard let bitRate = session.audioQuality.maxBitRate else {
            return t("File originale, senza conversione")
        }
        return t("Convertito in MP3 a %lld kbit/s", bitRate)
    }
}
