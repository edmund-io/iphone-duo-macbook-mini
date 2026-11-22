import CoreMedia
import Foundation
import VideoToolbox

enum SyntheticVideo {
    static let width = 320, height = 180

    static func packets(count: Int, keyframes: Set<Int>) throws -> [Data] {
        var packets: [Result<Data, Error>] = []
        let packetLock = NSLock()
        let firstPacket = DispatchSemaphore(value: 0)
        let encoder = try H264Encoder(width: width, height: height)
        let input = try colorFrame(width: width, height: height)
        for i in 0..<count {
            try encoder.submit(input, at: CMTime(value: Int64(i), timescale: 60), keyframe: keyframes.contains(i)) { result in
                packetLock.withLock {
                    packets.append(result.flatMap { data in
                        data.map(Result.success) ?? .failure(DesktopVideoError("VT dropped a fixture frame."))
                    })
                }
                firstPacket.signal()
            }
            if i == 0, firstPacket.wait(timeout: .now() + 2) != .success {
                throw DesktopVideoError("The first encoded frame waited for another screen update.")
            }
        }
        encoder.finish()
        return try packetLock.withLock { try packets.map { try $0.get() } }
    }

    static func colorFrame(width: Int = width, height: Int = height, blue: Bool = false) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &buffer) == kCVReturnSuccess,
              let buffer else { throw DesktopVideoError("Could not allocate a synthetic video frame.") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * stride + x * 4
                base[i] = blue ? 230 : 12
                base[i + 1] = 12
                base[i + 2] = blue ? 12 : 230
                base[i + 3] = 255
            }
        }
        return buffer
    }

}

final class SyntheticVideoVerifier {
    private var format: CMFormatDescription?
    private var decoder: VTDecompressionSession?
    private var frameNumber: Int64 = 0

    deinit { if let decoder { VTDecompressionSessionInvalidate(decoder) } }

    func verify(_ data: Data, blue: Bool = false) throws {
        let width = SyntheticVideo.width, height = SyntheticVideo.height
        frameNumber += 1
        let sample = try H264Packet.decode(data, format: &format, timestamp: CMTime(value: frameNumber, timescale: 60))
        guard let format else { throw DesktopVideoError("Missing H.264 format.") }
        if decoder == nil {
            let attributes = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA] as CFDictionary
            let status = VTDecompressionSessionCreate(allocator: nil, formatDescription: format,
                                                      decoderSpecification: nil, imageBufferAttributes: attributes,
                                                      outputCallback: nil, decompressionSessionOut: &decoder)
            guard status == noErr else { throw DesktopVideoError("Decoder initialization failed (\(status)).") }
        }
        guard let decoder else { throw DesktopVideoError("No decoder.") }
        var matches = false
        let status = VTDecompressionSessionDecodeFrame(decoder, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
            status, _, image, _, _ in
            guard status == noErr, let image, CVPixelBufferGetWidth(image) == width,
                  CVPixelBufferGetHeight(image) == height else { return }
            CVPixelBufferLockBaseAddress(image, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
            if let base = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self) {
                let offset = height / 2 * CVPixelBufferGetBytesPerRow(image) + width / 2 * 4
                let bright = blue ? 0 : 2
                let dark = blue ? 2 : 0
                matches = base[offset + bright] > 190 && base[offset + dark] < 40 && base[offset + 1] < 40
            }
        }
        guard status == noErr, matches else { throw DesktopVideoError("Decoded image failed the pixel check (\(status)).") }
    }
}
