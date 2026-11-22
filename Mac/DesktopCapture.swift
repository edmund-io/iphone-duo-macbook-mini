import CoreGraphics
import CoreMedia
import Foundation
import ScreenCaptureKit

@MainActor
final class DesktopCapture {
    private var generation = 0
    private var stream: SCStream?
    private var output: DesktopStreamOutput?

    func start(onFrame: @escaping (Data) -> Void, onError: @escaping (String) -> Void) async throws {
        stop()
        let run = generation
        let available = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard run == generation else { throw CancellationError() }
        let displayID = CompanionDisplay.preferredID()
        guard let display = available.displays.first(where: { $0.displayID == displayID }) else {
            throw DesktopVideoError("The Mac display is unavailable.")
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let scale = min(CGFloat(1), 1600 / max(filter.contentRect.width * CGFloat(filter.pointPixelScale),
                                                filter.contentRect.height * CGFloat(filter.pointPixelScale)))
        func pixels(_ points: CGFloat) -> Int {
            max(2, Int(points * CGFloat(filter.pointPixelScale) * scale) / 2 * 2)
        }
        let config = SCStreamConfiguration()
        config.width = pixels(filter.contentRect.width)
        config.height = pixels(filter.contentRect.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.showsCursor = true
        config.capturesAudio = false

        let output = try DesktopStreamOutput(width: config.width, height: config.height) { [weak self] result in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == run else { return }
                switch result {
                case .success(let packet): onFrame(packet)
                case .failure(let error):
                    self.stop()
                    onError(error.localizedDescription)
                }
            }
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        do {
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
            self.stream = stream
            self.output = output
            try await stream.startCapture()
            guard run == generation else {
                try? await stream.stopCapture()
                throw CancellationError()
            }
        } catch {
            if run == generation { stop() }
            throw error
        }
    }

    func requestKeyframe() { output?.requestKeyframe() }
    func setBackpressured(_ blocked: Bool) { output?.setBackpressured(blocked) }

    func stop() {
        generation += 1
        output?.invalidate()
        output = nil
        if let stream { Task { try? await stream.stopCapture() } }
        stream = nil
    }
}

private final class DesktopStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate {
    let queue = DispatchQueue(label: "DuoRemote.desktop-capture", qos: .userInteractive)
    private let onPacket: (Result<Data, Error>) -> Void
    private var encoder: H264Encoder?
    private var latest: CVPixelBuffer?
    private var hasNewPixels = false
    private var requiresKeyframe = true
    private var blocked = false
    private var lastTimestamp = CMTime.invalid

    init(width: Int, height: Int, onPacket: @escaping (Result<Data, Error>) -> Void) throws {
        self.onPacket = onPacket
        encoder = try H264Encoder(width: width, height: height, onPacket: onPacket)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { onPacket(.failure(error)) }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .screen, encoder != nil, sample.isValid,
              let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                  as? [[SCStreamFrameInfo: Any]],
              let raw = info.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw) else { return }
        switch status {
        case .complete, .started:
            guard let image = sample.imageBuffer else { return }
            latest = image
            hasNewPixels = true
            submitLatest()
        case .blank, .suspended:
            onPacket(.failure(DesktopVideoError("The Mac display stopped sharing. Wake or unlock the Mac and reconnect.")))
        default: break
        }
    }

    func invalidate() {
        queue.async {
            self.latest = nil
            self.encoder = nil
        }
    }

    func requestKeyframe() {
        queue.async {
            self.requiresKeyframe = true
            self.submitLatest()
        }
    }

    func setBackpressured(_ value: Bool) {
        queue.async {
            self.blocked = value
            if !value { self.submitLatest() }
        }
    }

    private func submitLatest() {
        guard !blocked, let encoder, let latest, hasNewPixels || requiresKeyframe else { return }
        let clock = CMClock.hostTimeClock.time
        // A refresh can reuse the last captured pixels, but the encoder still needs a later timestamp.
        let now = lastTimestamp.isValid && clock <= lastTimestamp
            ? CMTimeAdd(lastTimestamp, CMTime(value: 1, timescale: 1_000_000_000)) : clock
        lastTimestamp = now
        do {
            try encoder.submit(latest, at: now, keyframe: requiresKeyframe)
            hasNewPixels = false
            requiresKeyframe = false
        } catch {
            onPacket(.failure(error))
        }
    }
}
