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
        lastKeyframeRequest = -.infinity
    }
}

struct DesktopVideoView: UIViewRepresentable {
    let video: DesktopVideo

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ surface: Surface, context: Context) { surface.show(video.layer) }

    final class Surface: UIView {
        private weak var videoLayer: CALayer?

        func show(_ video: CALayer) {
            guard video.superlayer !== layer else { return }
            backgroundColor = .black
            layer.addSublayer(video)
            videoLayer = video
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let videoLayer, videoLayer.superlayer === layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            videoLayer.frame = bounds
            CATransaction.commit()
        }
    }
}
