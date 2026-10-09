import AVFoundation
import SwiftUI

/// Il Canvas di Spotify per il brano in corso (webapp `lib/canvas.svelte.ts`): un breve
/// video muto in loop dietro il lettore, fermo quando la musica è in pausa.
struct CanvasView: UIViewRepresentable {

    let url: URL
    let isPlaying: Bool
    /// Il primo fotogramma è pronto: da qui la copertina può lasciargli il posto.
    var onReady: () -> Void = {}

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        let player = AVQueuePlayer()
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        view.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        view.ready = view.playerLayer.observe(\.isReadyForDisplay) { layer, _ in
            if layer.isReadyForDisplay { DispatchQueue.main.async(execute: onReady) }
        }
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        if isPlaying { view.playerLayer.player?.play() } else { view.playerLayer.player?.pause() }
    }

    static func dismantleUIView(_ view: LayerView, coordinator: ()) {
        view.playerLayer.player?.pause()
    }

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var looper: AVPlayerLooper?
        var ready: NSKeyValueObservation?
    }
}
