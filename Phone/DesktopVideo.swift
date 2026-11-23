import AVFoundation
import CoreMedia
import SwiftUI
import UIKit

@MainActor
final class DesktopVideo: ObservableObject {
    fileprivate let layer = AVSampleBufferDisplayLayer()
    private let synchronizer = AVSampleBufferRenderSynchronizer()
    private let receiver: AVSampleBufferVideoRenderer.Receiver
    private var format: CMFormatDescription?
    private var lastKeyframeRequest: TimeInterval = -.infinity
    @Published private(set) var presentationSize = CGSize.zero
    var onNeedsKeyframe: (() -> Void)?

    init() {
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor
        layer.isHidden = true
        receiver = synchronizer.sampleBufferReceiver(adding: layer.sampleBufferRenderer)
        synchronizer.rate = 1
    }

    @discardableResult
    func receive(_ data: Data) -> Bool {
        do {
            let sample = try H264Packet.decode(data, format: &format, timestamp: CMClock.hostTimeClock.time)
            let result = receiver.enqueueImmediately(CMReadySampleBuffer(unsafeBuffer: sample))
            switch result {
            case .enqueued:
                if H264Packet.isKeyframe(data), let format {
                    let size = CMVideoFormatDescriptionGetPresentationDimensions(format, usePixelAspectRatio: true,
                                                                                 useCleanAperture: true)
                    if presentationSize != size { presentationSize = size }
                }
                layer.isHidden = false
                if H264Packet.isKeyframe(data) { lastKeyframeRequest = -.infinity }
                return true
            default:
                recover()
            }
        } catch {
            recover()
        }
        return false
    }

    private func recover() {
        if format != nil { receiver.flush() }
        format = nil
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastKeyframeRequest >= 0.25 {
            lastKeyframeRequest = now
            onNeedsKeyframe?()
        }
    }

    func reset() {
        format = nil
        receiver.flush()
        layer.isHidden = true
        presentationSize = .zero
        lastKeyframeRequest = -.infinity
    }
}

struct DesktopVideoView: UIViewRepresentable {
    @ObservedObject private var video: DesktopVideo
    @ObservedObject private var session: PhoneSession
    let interactionEnabled: Bool
    let resetID: Int
    let touchMode: DesktopTouchMode

    init(session: PhoneSession, interactionEnabled: Bool = true, resetID: Int = 0, touchMode: DesktopTouchMode = .tablet) {
        self.video = session.video
        self.session = session
        self.interactionEnabled = interactionEnabled
        self.resetID = resetID
        self.touchMode = touchMode
    }

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ surface: Surface, context: Context) {
        surface.show(video.layer, size: video.presentationSize,
                     interactive: interactionEnabled && session.streamReady,
                     send: session.send, resetID: resetID, touchMode: touchMode,
                     supportsNavigation: session.supportsNavigation)
    }

    static func dismantleUIView(_ surface: Surface, coordinator: ()) { surface.detach() }

    final class Surface: UIView {
        override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }
        private weak var videoLayer: CALayer?
        private var viewport = DesktopViewport(bounds: .zero, videoSize: .zero)
        private var gestures = DesktopGestures()
        private var interactive = false
        private var resetID: Int?
        private var send: (InputAction) -> Void = { _ in }
        private let fitButton = UIButton(type: .system)

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .black
            clipsToBounds = true
            isMultipleTouchEnabled = true
            accessibilityIdentifier = "desktopTouchSurface"
            accessibilityLabel = "Mac desktop"
            accessibilityTraits = [.image, .allowsDirectInteraction]

            var configuration = UIButton.Configuration.filled()
            configuration.title = "Fit"
            configuration.image = UIImage(systemName: "arrow.down.right.and.arrow.up.left")
            configuration.imagePadding = 4
            configuration.buttonSize = .mini
            configuration.cornerStyle = .capsule
            configuration.baseBackgroundColor = UIColor.black.withAlphaComponent(0.72)
            configuration.baseForegroundColor = .white
            fitButton.configuration = configuration
            fitButton.accessibilityLabel = "Fit desktop to screen"
            fitButton.accessibilityHint = "Resets desktop zoom and position."
            fitButton.addTarget(self, action: #selector(fitDesktop), for: .touchUpInside)
            fitButton.translatesAutoresizingMaskIntoConstraints = false
            fitButton.isHidden = true
            addSubview(fitButton)
            NSLayoutConstraint.activate([
                fitButton.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 8),
                fitButton.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 4),
                fitButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
            ])
        }

        required init?(coder: NSCoder) { nil }

        func show(_ video: CALayer, size: CGSize, interactive enabled: Bool, send: @escaping (InputAction) -> Void,
                  resetID: Int, touchMode: DesktopTouchMode, supportsNavigation: Bool) {
            if videoLayer !== video || viewport.videoSize != size || self.resetID != resetID || (interactive && !enabled) {
                cancelInput()
                viewport = DesktopViewport(bounds: bounds, videoSize: size)
            }
            emit(gestures.setMode(touchMode))
            let gestureHint: String
            switch touchMode {
            case .tablet:
                gestureHint = "Swipe to scroll. Hold, then drag to move an item. Pinch to zoom, slide two fingers to pan when zoomed, or tap with two fingers to right-click."
            case .pointer:
                gestureHint = "Tap to click, drag to move, use two fingers to scroll or right-click, and pinch to zoom."
            }
            accessibilityHint = supportsNavigation
                ? gestureHint + " Swipe three fingers sideways to switch desktops, up for Mission Control, or down for app windows."
                : gestureHint
            self.resetID = resetID
            interactive = enabled
            self.send = send
            videoLayer = video
            if video.superlayer !== layer { layer.insertSublayer(video, at: 0) }
            positionVideo()
        }

        func detach() {
            cancelInput()
            if videoLayer?.superlayer === layer { videoLayer?.removeFromSuperlayer() }
            videoLayer = nil
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { cancelInput() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if viewport.bounds != bounds {
                cancelInput()
                viewport = DesktopViewport(bounds: bounds, videoSize: viewport.videoSize)
            }
            positionVideo()
        }

        @objc private func fitDesktop() {
            cancelInput()
            viewport.fit()
            positionVideo()
        }

        private func positionVideo() {
            guard let videoLayer, videoLayer.superlayer === layer else { return }
            if videoLayer.frame != viewport.frame {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                videoLayer.frame = viewport.frame
                CATransaction.commit()
            }
            fitButton.isHidden = viewport.zoom <= 1 || !interactive
            // Let VoiceOver visit the separate Fit button once it appears.
            isAccessibilityElement = interactive && fitButton.isHidden
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard interactive, let time = touches.map(\.timestamp).min() else { return }
            emit(gestures.begin(locations(touches), at: time, viewport: viewport))
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard interactive, let time = touches.map(\.timestamp).max() else { return }
            // Use one event's complete contact geometry when distinguishing parallel motion from a pinch.
            let all = event?.allTouches?.filter { $0.view === self } ?? touches
            emit(gestures.move(locations(all), at: time, viewport: &viewport))
            positionVideo()
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard interactive, let time = touches.map(\.timestamp).max() else { return }
            let sample = event?.allTouches?.filter { $0.view === self } ?? touches
            emit(gestures.end(locations(touches), at: time, viewport: &viewport, lastSample: locations(sample)))
            positionVideo()
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { cancelInput() }

        private func locations(_ touches: Set<UITouch>) -> [Int: CGPoint] {
            Dictionary(uniqueKeysWithValues: touches.filter { $0.type == .direct }.map {
                (Int(bitPattern: ObjectIdentifier($0)), $0.preciseLocation(in: self))
            })
        }

        private func cancelInput() { emit(gestures.cancel()) }

        private func emit(_ actions: [InputAction]) {
            for action in actions { send(action) }
        }
    }
}
