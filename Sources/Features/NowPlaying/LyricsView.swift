import SwiftUI

/// Colori della schermata dei testi, ricavati dalla tinta del brano.
/// Nell'originale il testo è scuro su un fondo chiaro tratto dalla copertina,
/// non il contrario: qui la tinta viene schiarita di conseguenza.
enum LyricsPalette {

    static func background(from tint: Color) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(tint).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // Si mantiene la tinta accesa e si alza solo la luminosità quanto basta
        // perché il testo nero resti leggibile: nell'originale la scheda è viva,
        // non un grigio slavato.
        return Color(UIColor(
            hue: hue,
            saturation: min(max(saturation, 0.62), 0.92),
            brightness: min(max(brightness * 1.35, 0.62), 0.82),
            alpha: 1
        ))
    }

    /// Righe già cantate e riga in corso.
    static let sung = Color.black.opacity(0.88)
    /// Righe ancora da cantare.
    static let upcoming = Color.black.opacity(0.38)
}

/// Scheda del testo sotto il lettore: fondo pieno del colore della copertina,
/// righe già cantate in nero pieno e le successive smorzate, con il pulsante
/// per aprire il testo a pagina intera.
struct LyricsCard: View {

    let lyric: LyricsPayload.Lyric
    let tint: Color
    /// Posizione corrente, per capire quale riga sta suonando.
    let elapsed: Double
    let action: () -> Void

    private var background: Color { LyricsPalette.background(from: tint) }

    /// Righe mostrate: da quella in corso in avanti.
    private var lines: [String] {
        guard let all = lyric.line, !all.isEmpty else { return [] }
        let milliseconds = Int(elapsed * 1000)
        let current = all.lastIndex { ($0.start ?? 0) <= milliseconds } ?? 0
        return all[current...].prefix(4).map { $0.value.isEmpty ? "♪" : $0.value }
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Anteprima del testo")
                    .font(Typography.system(16, .bold))
                    .foregroundStyle(LyricsPalette.sung)

                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text(line)
                            .font(Typography.system(21, .bold))
                            .foregroundStyle(index == lines.count - 1 ? LyricsPalette.upcoming : LyricsPalette.sung)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                Text("Mostra il testo")
                    .font(Typography.system(14, .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .frame(height: 36)
                    .background(Capsule().fill(Color.white))
                    .padding(.top, 2)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(background)
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.99))
        .accessibilityLabel("Apri il testo del brano")
    }
}

/// Testo del brano a pagina intera.
///
/// Sale dal basso coprendo tutto lo schermo e si chiude trascinandola giù,
/// come nell'originale. Non è un foglio di sistema: quelli su iOS 26 lasciano
/// un margine tutto intorno e non riempirebbero la pagina.
struct LyricsView: View {

    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    let song: Song
    let lyric: LyricsPayload.Lyric
    let tint: Color
    /// Sul Mac, dentro il pannello a destra o la vista allargata: solo le righe,
    /// senza testata né comandi (ci sono già attorno), con questo corpo del carattere.
    var embeddedFontSize: CGFloat? = nil

    @State private var isVisible = false
    @State private var dragOffset: CGFloat = 0

    private var isEmbedded: Bool { embeddedFontSize != nil }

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
        GeometryReader { proxy in
            ZStack {
                background.ignoresSafeArea()

                VStack(spacing: 0) {
                    if !isEmbedded { header }

                    ScrollViewReader { scroller in
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 20) {
                                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                                    Text(line.value.isEmpty ? "♪" : line.value)
                                        .font(Typography.system(embeddedFontSize ?? 25, .bold))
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
                            .padding(.top, 20)
                            .padding(.bottom, 40)
                        }
                        // Le ultime righe sfumano invece di finire sotto i comandi.
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .black, location: 0),
                                    .init(color: .black, location: 0.86),
                                    .init(color: .black.opacity(0), location: 1)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .onChange(of: activeIndex) { _, index in
                            guard let index else { return }
                            withAnimation(.easeInOut(duration: 0.35)) {
                                scroller.scrollTo(index, anchor: .center)
                            }
                        }
                    }

                    if !isEmbedded { footer }
                }
            }
            .offset(y: isEmbedded ? 0 : isVisible ? dragOffset : proxy.size.height)
            .gesture(
                isEmbedded ? nil : DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        dragOffset = max(0, value.translation.height)
                    }
                    .onEnded { value in
                        if value.translation.height > 70 || value.predictedEndTranslation.height > 140 {
                            close()
                        } else {
                            withAnimation(Theme.Motion.sheet) { dragOffset = 0 }
                        }
                    }
            )
        }
        .ignoresSafeArea()
        .presentationBackground(.clear)
        .onAppear {
            withAnimation(Theme.Motion.sheet) { isVisible = true }
        }
    }

    private func close() {
        withAnimation(Theme.Motion.sheet) {
            isVisible = false
            dragOffset = 0
        }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            dismiss()
        }
    }

    private func colour(for index: Int) -> Color {
        guard let activeIndex else { return LyricsPalette.sung }
        return index <= activeIndex ? LyricsPalette.sung : LyricsPalette.upcoming
    }

    private var header: some View {
        HStack {
            Button { close() } label: {
                Image(systemName: "chevron.down")
                    .font(Typography.system(17, .semibold))
                    .foregroundStyle(LyricsPalette.sung)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Chiudi il testo")

            Spacer(minLength: 0)

            VStack(spacing: 1) {
                Text(song.title)
                    .font(Typography.system(15, .bold))
                    .foregroundStyle(LyricsPalette.sung)
                    .lineLimit(1)
                Text(song.artist ?? "")
                    .font(Typography.system(14))
                    .foregroundStyle(LyricsPalette.sung.opacity(0.72))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.horizontal, 12)
        .padding(.top, 54)
    }

    /// In fondo restano avanzamento e riproduzione, così non serve tornare
    /// indietro per mettere in pausa.
    private var footer: some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "square.and.arrow.up")
                    .font(Typography.system(19))
                    .foregroundStyle(LyricsPalette.sung.opacity(0.9))
                Spacer()
                Image(systemName: "ellipsis")
                    .font(Typography.system(19))
                    .foregroundStyle(LyricsPalette.sung.opacity(0.9))
            }
            .padding(.bottom, 4)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.18))
                    Capsule()
                        .fill(LyricsPalette.sung)
                        .frame(width: max(0, proxy.size.width * player.progress))
                }
                .frame(height: 3)
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 8)

            HStack {
                Text(Song.formatDuration(Int(player.elapsed)))
                Spacer()
                Text("-" + Song.formatDuration(Int(max(0, player.duration - player.elapsed))))
            }
            .font(Typography.system(11))
            .foregroundStyle(LyricsPalette.sung.opacity(0.75))
            .monospacedDigit()

            Button {
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle().fill(Color.white)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(Typography.system(24))
                        .foregroundStyle(Color(hex: 0x121212))
                        .offset(x: player.isPlaying ? 0 : 2)
                }
                .frame(width: 58, height: 58)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))
            .accessibilityLabel(player.isPlaying ? "Metti in pausa" : "Riproduci")
            .padding(.top, 2)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 42)
    }
}
