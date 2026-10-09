import SwiftUI

/// "Connetti a un dispositivo", come Spotify Connect (webapp `DeviceSheet.svelte`):
/// questo telefono e gli altri aperti con lo stesso account; quello che suona è verde.
/// Un tocco su un altro gli passa la musica, su questo la prende ("Ascolta qui").
struct DeviceSheet: View {

    @EnvironmentObject private var player: PlayerEngine
    @ObservedObject private var connect = ConnectService.shared
    @Environment(\.sheetDismiss) private var dismiss
    @State private var volume: Double = 1

    private var hereActive: Bool { player.remote == nil && player.isPlaying }
    private var remote: ConnectService.Device? { connect.devices.first { $0.id == player.remote?.id } }

    var body: some View {
        ZStack {
            Theme.Color.sheet.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Connetti a un dispositivo")
                        .font(Typography.system(20, .bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .padding(.horizontal, Theme.Metric.screenPadding)
                        .padding(.top, 18)
                        .padding(.bottom, 8)

                    row(icon: hereActive ? "speaker.wave.2.fill" : "iphone", name: connect.deviceName, sub: t("Questo dispositivo"), isOn: hereActive) {
                        if player.remote != nil { player.playHere() }
                    }

                    if connect.enabled {
                        ForEach(connect.devices) { device in
                            let isOn = connect.active == device.id && device.status?.playing == true
                            row(
                                icon: isOn ? "speaker.wave.2.fill" : Self.icon(device.kind),
                                name: device.name,
                                sub: device.status?.song.map { "\($0.title) • \($0.artist ?? "")" } ?? t("Pronto"),
                                isOn: isOn
                            ) {
                                if connect.active != device.id, player.hasActiveTrack { connect.transfer(to: device.id) }
                            }
                        }
                        // il volume di un computer si comanda da qui; un telefono ha i suoi tasti
                        if let remote, remote.kind == "computer" {
                            HStack(spacing: 12) {
                                Image(systemName: "speaker.wave.2")
                                    .foregroundStyle(Theme.Color.textSecondary)
                                Slider(value: $volume, in: 0...1) { editing in
                                    if !editing { connect.command(remote.id, "volume", volume) }
                                }
                                .tint(Theme.Color.accent)
                                .accessibilityLabel("Volume")
                            }
                            .padding(.horizontal, Theme.Metric.screenPadding)
                            .padding(.vertical, 8)
                            .onAppear { volume = remote.status?.volume ?? 1 }
                        }
                        if connect.devices.isEmpty {
                            hint("Apri yG Music su un altro dispositivo con lo stesso account: comparirà qui, e potrai passargli la musica.")
                        }
                    } else {
                        hint("Il controllo da altri dispositivi è spento.")
                    }

                    HStack(spacing: 4) {
                        AirPlayRouteButton(tint: UIColor(Theme.Color.textPrimary), size: 22, identifier: "devices.route", showsDeviceName: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "AirPlay")
                                .font(Typography.system(16, .semibold))
                                .foregroundStyle(Theme.Color.textPrimary)
                            Text("Altoparlanti e TV vicini")
                                .font(Typography.system(13))
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Theme.Metric.screenPadding - 8)
                    .frame(height: 60)
                }
            }
        }
    }

    static func icon(_ kind: String) -> String {
        switch kind {
        case "phone": return "iphone"
        case "tablet": return "ipad"
        default: return "laptopcomputer"
        }
    }

    private func row(icon: String, name: String, sub: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            dismiss()
            action()
        } label: {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(Typography.system(22))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(Typography.system(16, .semibold))
                        .lineLimit(1)
                    Text(sub)
                        .font(Typography.system(13))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(isOn ? Theme.Color.accent : Theme.Color.textPrimary)
            .padding(.horizontal, Theme.Metric.screenPadding)
            .frame(height: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func hint(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(Typography.system(13))
            .foregroundStyle(Theme.Color.textSecondary)
            .padding(.horizontal, Theme.Metric.screenPadding)
            .padding(.vertical, 12)
    }
}
