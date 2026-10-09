import SwiftUI

/// I link di yG Music, gli stessi della webapp (`lib/share.ts`, `pathOf`): si aprono solo per
/// chi può entrare in yrb4g.com. Un brano non ha una pagina sua: il link apre il suo album
/// con il brano evidenziato.
enum YGLink {
    private static func url(_ base: URL?, _ path: String, _ query: [URLQueryItem] = []) -> URL? {
        guard let base, var components = URLComponents(url: base.appendingPathComponent("app/\(path)"), resolvingAgainstBaseURL: false) else { return nil }
        if !query.isEmpty { components.queryItems = query }
        return components.url
    }

    static func song(_ song: Song, base: URL?) -> URL? {
        guard let albumId = song.albumId, !albumId.isEmpty else { return nil }
        return url(base, "album/\(albumId)", [URLQueryItem(name: "brano", value: song.id)])
    }
    static func album(_ id: String, base: URL?) -> URL? { url(base, "album/\(id)") }
    static func artist(_ id: String, base: URL?) -> URL? { url(base, "artista/\(id)") }
    /// Una playlist propria porta la sua chiave: così si apre anche per gli altri.
    static func playlist(_ playlist: Playlist, base: URL?) -> URL? {
        url(base, "playlist/\(playlist.id)", playlist.chiave.map { [URLQueryItem(name: "chiave", value: $0)] } ?? [])
    }

    /// La pagina radio di un brano (`tr-`) o di un artista (`ar-`), come "Vai alla radio" di Spotify.
    static func radio(seed: String, name: String, coverArt: String?) -> Route {
        .mix(RuscelloMix(id: "mx-radio-\(seed)", kind: .radio, name: name, artists: [], coverArt: coverArt).asMix)
    }
}

/// Voce "Condividi" di un menu: apre il foglio di condivisione di sistema.
struct ShareRow: View {
    let url: URL?
    let title: String

    var body: some View {
        if let url {
            ShareLink(item: url, subject: Text(title)) {
                ActionRowLabel(symbol: "square.and.arrow.up", title: "Condividi")
            }
            .buttonStyle(.plain)
        }
    }
}

/// "Crediti" come in Spotify: chi suona, ha scritto e prodotto il brano (`/app/api/brano/:id/crediti`).
struct CreditsSheet: View {

    @EnvironmentObject private var session: AppSession
    let song: Song

    private struct Credits: Decodable {
        struct Person: Decodable { let name: String; let roles: [String] }
        let people: [Person]
        let sources: [String]
    }
    @State private var credits: Credits?

    private static let roles = [
        "main artist": "Artista principale", "featured artist": "Artista ospite", "performer": "Interprete",
        "writer": "Autore del brano", "lyricist": "Autore del testo", "composer": "Compositore",
        "producer": "Produttore", "vocal": "Voce", "mixing engineer": "Tecnico del mix",
        "mastering engineer": "Tecnico del mastering"
    ]
    private func role(_ raw: String) -> String { Self.roles[raw].map { t($0) } ?? raw.prefix(1).uppercased() + raw.dropFirst() }

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Crediti")
                        .font(Typography.system(20, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                    Text("\(song.title) · \(song.artist ?? "")")
                        .font(Typography.system(13))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)

                    if let credits {
                        if credits.people.isEmpty {
                            Text("Spotify non ha crediti per questo brano.")
                                .font(Typography.system(14))
                                .foregroundStyle(Theme.Color.textSecondary)
                                .padding(.top, 12)
                        }
                        ForEach(credits.people, id: \.name) { person in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.name)
                                    .font(Typography.system(16))
                                    .foregroundStyle(Theme.Color.textPrimary)
                                Text(person.roles.map(role).joined(separator: " • "))
                                    .font(Typography.system(14))
                                    .foregroundStyle(Theme.Color.textSecondary)
                            }
                        }
                        if !credits.sources.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Fonti").font(Typography.system(13, .bold)).foregroundStyle(Theme.Color.textPrimary)
                                Text(credits.sources.joined(separator: ", "))
                                    .font(Typography.system(13))
                                    .foregroundStyle(Theme.Color.textSecondary)
                            }
                            .padding(.top, 8)
                        }
                    } else {
                        ProgressView().tint(Theme.Color.textSecondary).frame(maxWidth: .infinity).padding(.top, 24)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Metric.screenPadding)
                .padding(.top, 16)
                .padding(.bottom, 32)
            }
        }
        .task {
            credits = (try? await session.ruscello?.get("brano/\(song.id)/crediti", as: Credits.self)) ?? Credits(people: [], sources: [])
        }
    }
}
