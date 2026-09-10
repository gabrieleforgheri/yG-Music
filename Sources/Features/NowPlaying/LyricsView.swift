import SwiftUI

/// Colori della schermata dei testi, ricavati dalla tinta del brano.
/// Nell'originale il testo è scuro su un fondo chiaro tratto dalla copertina,
/// non il contrario: qui la tinta viene schiarita di conseguenza.
enum LyricsPalette {

    static func background(from tint: Color) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(tint).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(UIColor(
            hue: hue,
            saturation: min(saturation, 0.30),
            brightness: max(brightness, 0.52),
            alpha: 1
        ))
    }

    /// Righe già cantate e riga in corso.
    static let sung = Color.black.opacity(0.88)
    /// Righe ancora da cantare.
    static let upcoming = Color.black.opacity(0.38)
}

/// Anteprima del testo mostrata in fondo alla schermata di riproduzione,
/// che si apre a pagina intera al tocco.
struct LyricsPreviewCard: View {

    let lyric: LyricsPayload.Lyric
    let tint: Color
    /// Righe da evidenziare, in genere quella corrente e le successive.
    let lines: [String]
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Anteprima del testo")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(LyricsPalette.sung)

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(lines.prefix(2).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(LyricsPalette.sung)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LyricsPalette.background(from: tint))
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
        .accessibilityLabel("Apri il testo del brano")
    }
}

/// Testo del brano a pagina intera. Quando è sincronizzato la riga corrente
/// resta in evidenza e la pagina scorre da sola.
struct LyricsView: View {

    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    let song: Song
    let lyric: LyricsPayload.Lyric
    let tint: Color

    private var background: Color { LyricsPalette.background(from: tint) }
    private var lines: [LyricsPayload.Line] { lyric.line ?? [] }
    private var isSynced: Bool { lyric.synced == true && lines.contains { $0.start != nil } }

    /// Indice della riga che corrisponde al momento in riproduzione.
    private var activeIndex: Int? {
        guard isSynced else { return nil }
        let milliseconds = Int(player.elapsed * 1000)
        return lines.lastIndex { ($0.start ?? 0) <= milliseconds }
    }

    var body: some View {
        ZStack {
            background.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                                Text(line.value.isEmpty ? "♪" : line.value)
                                    .font(.system(size: 25, weight: .bold))
                                    .foregroundStyle(colour(for: index))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(index)
                                    .onTapGesture {
                                        if let start = line.start {
                                            player.seek(to: Double(start) / 1000)
                                        }
                                    }
                            }
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 24)
                    }
                    .onChange(of: activeIndex) { _, index in
                        guard let index else { return }
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(index, anchor: .center)
                        }
                    }
                }

                footer
            }
        }
        .presentationBackground(background)
    }

    private func colour(for index: Int) -> Color {
        guard let activeIndex else { return LyricsPalette.sung }
        return index <= activeIndex ? LyricsPalette.sung : LyricsPalette.upcoming
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(LyricsPalette.sung)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Chiudi il testo")

            Spacer(minLength: 0)

            VStack(spacing: 1) {
                Text(song.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(LyricsPalette.sung)
                    .lineLimit(1)
                Text(song.artist ?? "")
                    .font(.system(size: 13))
                    .foregroundStyle(LyricsPalette.sung.opacity(0.7))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    /// In fondo restano avanzamento e riproduzione, così non serve tornare indietro
    /// per mettere in pausa.
    private var footer: some View {
        VStack(spacing: 10) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.18))
                    Capsule()
                        .fill(LyricsPalette.sung)
                        .frame(width: max(0, proxy.size.width * player.progress))
                }
            }
            .frame(height: 3)

            HStack {
                Text(Song.formatDuration(Int(player.elapsed)))
                Spacer()
                Text("-" + Song.formatDuration(Int(max(0, player.duration - player.elapsed))))
            }
            .font(.system(size: 11))
            .foregroundStyle(LyricsPalette.sung.opacity(0.75))
            .monospacedDigit()

            Button {
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle().fill(Color.white)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.black)
                        .offset(x: player.isPlaying ? 0 : 2)
                }
                .frame(width: 56, height: 56)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))
            .accessibilityLabel(player.isPlaying ? "Metti in pausa" : "Riproduci")
            .padding(.top, 2)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 16)
    }
}
