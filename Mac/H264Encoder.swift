import CoreMedia
import Foundation
import VideoToolbox

struct DesktopVideoError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

final class H264Encoder {
    private let session: VTCompressionSession
    private let onPacket: (Result<Data, Error>) -> Void

    init(width: Int, height: Int, onPacket: @escaping (Result<Data, Error>) -> Void) throws {
        self.onPacket = onPacket
        var created: VTCompressionSession?
        let specification = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: true] as CFDictionary
        let status = VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
                                                codecType: kCMVideoCodecType_H264, encoderSpecification: specification,
                                                imageBufferAttributes: nil, compressedDataAllocator: nil,
                                                outputCallback: nil, refcon: nil, compressionSessionOut: &created)
        guard status == noErr, let created else {
            throw DesktopVideoError("Could not open the low-latency H.264 encoder (\(status)).")
        }
        session = created
        do {
            let properties: [CFString: Any] = [
                kVTCompressionPropertyKey_RealTime: true,
                kVTCompressionPropertyKey_AllowFrameReordering: false,
                kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_ConstrainedBaseline_AutoLevel,
                kVTCompressionPropertyKey_ExpectedFrameRate: 60,
                kVTCompressionPropertyKey_AverageBitRate: min(8_000_000, max(500_000, width * height * 7)),
                kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 1.0
            ]
            for (key, value) in properties {
                let result = VTSessionSetProperty(created, key: key, value: value as CFTypeRef)
                guard result == noErr else {
                    throw DesktopVideoError("Could not configure \(key) for screen streaming (\(result)).")
                }
            }
            let prepared = VTCompressionSessionPrepareToEncodeFrames(created)
            guard prepared == noErr else {
                throw DesktopVideoError("The screen encoder could not start (\(prepared)).")
            }
        } catch {
            VTCompressionSessionInvalidate(created)
            throw error
        }
    }

    deinit { VTCompressionSessionInvalidate(session) }

    func submit(_ image: CVPixelBuffer, at timestamp: CMTime, keyframe: Bool) throws {
        let properties = keyframe ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        let result = VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: timestamp,
                                                     duration: .invalid, frameProperties: properties, infoFlagsOut: nil) {
            [onPacket] status, flags, sample in
            if status != noErr {
                onPacket(.failure(DesktopVideoError("The screen encoder stopped (\(status)).")))
            } else if !flags.contains(.frameDropped), let sample {
                onPacket(Result { try H264Packet.encode(sample) })
            }
        }
        guard result == noErr else { throw DesktopVideoError("Could not encode a screen frame (\(result)).") }
    }

    func finish() {
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
    }
}
