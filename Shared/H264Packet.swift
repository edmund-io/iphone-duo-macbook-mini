import CoreMedia
import Foundation

/// One VideoToolbox access unit per message. A sync frame carries fresh SPS/PPS so
/// a receiver can join a running stream or recover after discarded video.
enum H264Packet {
    enum PacketError: Error { case invalidFrame, missingKeyframe }

    static func isKeyframe(_ data: Data) -> Bool { data.first == 1 }

    static func encode(_ sample: CMSampleBuffer) throws -> Data {
        guard let block = sample.dataBuffer, let format = sample.formatDescription,
              format.nalUnitHeaderLength == 4 else { throw PacketError.invalidFrame }
        let key = sample.sampleAttachments.first?[.notSync] as? Bool != true
        let bytes = try block.dataBytes()
        guard !bytes.isEmpty else { throw PacketError.invalidFrame }
        var packet = Data([key ? 1 : 0])
        if key {
            let sets = format.parameterSets
            guard sets.count == 2 else { throw PacketError.invalidFrame }
            for set in sets {
                guard (1...Int(UInt16.max)).contains(set.count) else { throw PacketError.invalidFrame }
                packet.append(UInt8(set.count >> 8))
                packet.append(UInt8(truncatingIfNeeded: set.count))
                packet.append(set)
            }
        }
        packet.append(bytes)
        return packet
    }

    static func decode(_ data: Data, format: inout CMFormatDescription?, timestamp: CMTime) throws -> CMSampleBuffer {
        guard let flag = data.first, flag <= 1 else { throw PacketError.invalidFrame }
        var index = data.startIndex + 1
        var currentFormat = format
        if flag == 1 {
            var sets: [Data] = []
            for expectedType in [7, 8] {
                guard data.endIndex - index >= 2 else { throw PacketError.invalidFrame }
                let length = Int(data[index]) << 8 | Int(data[index + 1])
                index += 2
                guard length > 0, length <= data.endIndex - index,
                      data[index] & 0x1f == expectedType else { throw PacketError.invalidFrame }
                sets.append(data.subdata(in: index..<(index + length)))
                index += length
            }
            currentFormat = try CMFormatDescription(h264ParameterSets: sets)
        }
        guard let currentFormat else { throw PacketError.missingKeyframe }
        let size = currentFormat.dimensions
        guard (1...4096).contains(size.width), (1...4096).contains(size.height),
              data.endIndex > index else { throw PacketError.invalidFrame }

        // Validate the AVCC length prefixes before handing an access unit to the decoder.
        var cursor = index
        var hasIDR = false
        while cursor < data.endIndex {
            guard data.endIndex - cursor >= 4 else { throw PacketError.invalidFrame }
            let length = data[cursor..<(cursor + 4)].reduce(0) { ($0 << 8) | Int($1) }
            cursor += 4
            guard length > 0, length <= data.endIndex - cursor else { throw PacketError.invalidFrame }
            hasIDR = hasIDR || data[cursor] & 0x1f == 5
            cursor += length
        }
        guard hasIDR == (flag == 1) else { throw PacketError.invalidFrame }
        let sampleSize = data.endIndex - index
        let block = try CMBlockBuffer(length: sampleSize)
        try data.withUnsafeBytes { bytes in
            try block.replaceDataBytes(with: UnsafeRawBufferPointer(rebasing: bytes[(index - data.startIndex)...]))
        }
        let timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: timestamp, decodeTimeStamp: .invalid)
        let sample = try CMSampleBuffer(dataBuffer: block, formatDescription: currentFormat, numSamples: 1,
                                        sampleTimings: [timing], sampleSizes: [sampleSize])
        sample.sampleAttachments[0][.displayImmediately] = true
        sample.sampleAttachments[0][.notSync] = flag == 0
        format = currentFormat
        return sample
    }
}
