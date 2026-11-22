import CoreMedia
import Foundation

/// Standalone macOS integration check using real codec hardware and synthetic red pixels.
@main
enum VideoCodecCheck {
    static func main() throws {
        let bytes = try SyntheticVideo.packets(count: 4, keyframes: [0, 3])
        guard bytes.count == 4, H264Packet.isKeyframe(bytes[0]), !H264Packet.isKeyframe(bytes[1]),
              H264Packet.isKeyframe(bytes[3]) else { throw DesktopVideoError("Missing keyframe or interframe.") }
        let viewer = SyntheticVideoVerifier()
        try viewer.verify(bytes[0])
        try viewer.verify(bytes[1])

        var format: CMFormatDescription?
        do {
            _ = try H264Packet.decode(bytes[2], format: &format, timestamp: .zero)
            throw DesktopVideoError("Accepted a dependent frame without its reference.")
        } catch H264Packet.PacketError.missingKeyframe {}
        do {
            _ = try H264Packet.decode(bytes[0].dropLast(), format: &format, timestamp: .zero)
            throw DesktopVideoError("Accepted a truncated access unit.")
        } catch H264Packet.PacketError.invalidFrame {}

        try SyntheticVideoVerifier().verify(bytes[3])
        print("H.264 round trip passed: first keyframe, dependent frame, malformed data, and fresh independent keyframe.")
    }
}
