import SwiftUI
import AVFoundation
import QuartzCore

// News preview and detail can share immutable frames without sharing playback.
final class BloomBoxPreparedGIF: @unchecked Sendable {
    let source: URL
    let file: URL
    let frames: ([CGImage], [NSNumber], Double)

    init(source: URL, file: URL, frames: ([CGImage], [NSNumber], Double)) {
        self.source = source
        self.file = file
        self.frames = frames
    }
}

/// One BloomBox playback view for wallpapers, GIF widgets and news cards.
/// Playback suspends in background and when Reduce Motion is requested.
struct BloomBoxAnimatedWallpaper: View {
    let url: URL
    let fit: Bool
    let paused: Bool
    var clearBackground = false
    var preparedGIF: BloomBoxPreparedGIF? = nil

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        BloomBoxMotionPlayer(
            url: url,
            fit: fit,
            playing: appeared && scenePhase == .active && !paused && !reduceMotion,
            transparentGIF: clearBackground, preparedGIF: preparedGIF
        )
        .onAppear { appeared = true }
        .onDisappear { appeared = false }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct BloomBoxMotionPlayer: UIViewRepresentable {
    let url: URL
    let fit: Bool
    let playing: Bool
    let transparentGIF: Bool
    let preparedGIF: BloomBoxPreparedGIF?

    func makeUIView(context: Context) -> BloomBoxMotionSurface {
        BloomBoxMotionSurface()
    }

    func updateUIView(_ surface: BloomBoxMotionSurface, context: Context) {
        surface.configure(url: url, fit: fit, playing: playing,
                          transparentGIF: transparentGIF, preparedGIF: preparedGIF)
    }

    static func dismantleUIView(_ surface: BloomBoxMotionSurface, coordinator: ()) {
        surface.releasePlayback()
    }
}

private final class BloomBoxMotionSurface: UIView {
    private let movieLayer = AVPlayerLayer()
    private let gifLayer = CALayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var framesAnimation: CAKeyframeAnimation?
    private var currentURL: URL?
    private var prepared: BloomBoxPreparedGIF?
    private var decoding: Progress?
    private var generation = UUID()
    private var shouldPlay = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        layer.addSublayer(movieLayer)
        layer.addSublayer(gifLayer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        clipsToBounds = true
        layer.addSublayer(movieLayer)
        layer.addSublayer(gifLayer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard movieLayer.frame != bounds || gifLayer.frame != bounds else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        movieLayer.frame = bounds
        gifLayer.frame = bounds
        CATransaction.commit()
    }

    func configure(url: URL, fit: Bool, playing: Bool, transparentGIF: Bool, preparedGIF: BloomBoxPreparedGIF?) {
        let isGIF = url.pathExtension.lowercased() == "gif"
        shouldPlay = playing
        let color: UIColor = isGIF && transparentGIF ? .clear : .black
        if backgroundColor != color { backgroundColor = color }
        let gravity: AVLayerVideoGravity = fit ? .resizeAspect : .resizeAspectFill
        if movieLayer.videoGravity != gravity { movieLayer.videoGravity = gravity }
        let contents: CALayerContentsGravity = fit ? .resizeAspect : .resizeAspectFill
        if gifLayer.contentsGravity != contents { gifLayer.contentsGravity = contents }

        if currentURL != url || prepared !== preparedGIF {
            releasePlayback()
            currentURL = url
            shouldPlay = playing
            if let preparedGIF {
                prepared = preparedGIF
                installGIF(preparedGIF.frames)
            } else if isGIF { prepareGIF(url) } else { prepareVideo(url) }
        }
        updatePlayback()
    }

    private func prepareVideo(_ url: URL) {
        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
        movieLayer.player = queue
        player = queue
    }

    private func prepareGIF(_ url: URL) {
        let expectedGeneration = generation
        let job = Progress.discreteProgress(totalUnitCount: 1)
        decoding = job
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let interval = BloomPerformance.begin("GIFDecode")
            let frames = try? BloomBoxMotionMedia.gifFrames(url, cancelled: { job.isCancelled })
            BloomPerformance.end("GIFDecode", interval)
            guard !job.isCancelled else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == expectedGeneration,
                      self.currentURL == url, let frames else { return }
                self.decoding = nil
                self.installGIF(frames)
                self.updatePlayback()
            }
        }
    }

    private func installGIF(_ frames: ([CGImage], [NSNumber], Double)) {
        gifLayer.contents = frames.0.first
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = frames.0
        animation.keyTimes = frames.1
        animation.duration = frames.2
        animation.calculationMode = .discrete
        animation.repeatCount = .infinity
        framesAnimation = animation
    }

    private func updatePlayback() {
        if let player {
            if shouldPlay && player.timeControlStatus == .paused { player.play() }
            if !shouldPlay && player.timeControlStatus != .paused { player.pause() }
        }
        if shouldPlay, let framesAnimation {
            if gifLayer.animation(forKey: "BloomBoxGIF") == nil {
                gifLayer.add(framesAnimation, forKey: "BloomBoxGIF")
            }
        } else if gifLayer.animation(forKey: "BloomBoxGIF") != nil {
            gifLayer.removeAnimation(forKey: "BloomBoxGIF")
        }
    }

    func releasePlayback() {
        decoding?.cancel()
        decoding = nil
        generation = UUID()
        player?.pause()
        looper?.disableLooping()
        player?.removeAllItems()
        movieLayer.player = nil
        player = nil
        looper = nil
        gifLayer.removeAllAnimations()
        gifLayer.contents = nil
        framesAnimation = nil
        prepared = nil
        currentURL = nil
    }

    deinit { decoding?.cancel(); player?.pause() }
}
