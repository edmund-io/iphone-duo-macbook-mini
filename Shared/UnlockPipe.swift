import Foundation

/// Ordered, credit-controlled bytes for exactly one Apple Screen Sharing connection.
/// Reads grant credit as the client consumes bytes, including partial reads of large RFB messages.
@MainActor
final class UnlockPipe {
    static let chunkSize = 64 * 1024
    static let windowSize = 8 * chunkSize

    let id: UInt32
    var onFailure: ((Error) -> Void)?
    private weak var channel: PeerChannel?
    private var ready = false
    private var failure: UnlockPipeError?
    private var opening: CheckedContinuation<Void, Error>?
    private var reader: (maximum: Int, continuation: CheckedContinuation<Data, Error>)?
    private var input = Data()
    private var consumed = 0
    private var outstanding = 0
    private var queuedBytes = 0
    private struct Write {
        var data: Data
        let completion: CheckedContinuation<Void, Error>
    }
    private var writes: [Write] = []

    init(id: UInt32, channel: PeerChannel) {
        self.id = id
        self.channel = channel
    }

    func waitForOpen() async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            if let failure { throw failure }
            guard !ready else { return }
            try await withCheckedThrowingContinuation { opening = $0 }
        } onCancel: { Task { @MainActor in self.close() } }
    }

    func opened() {
        guard failure == nil, !ready else { return }
        ready = true
        let waiter = opening
        opening = nil
        waiter?.resume()
    }

    func accept() {
        guard failure == nil, !ready else { return }
        opened()
        channel?.send(.unlockOpened(id: id))
    }

    func read(maximum: Int) async throws -> Data {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            if failure == .serviceClosed, maximum > 0, !input.isEmpty { return consume(maximum) }
            if let failure { throw failure }
            guard maximum > 0, ready, reader == nil else { throw UnlockPipeError.invalidStream }
            if !input.isEmpty { return consume(maximum) }
            return try await withCheckedThrowingContinuation { reader = (maximum, $0) }
        } onCancel: { Task { @MainActor in self.close() } }
    }

    func write(_ data: Data) async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            if let failure { throw failure }
            guard ready, data.count <= Self.windowSize - queuedBytes, writes.count < 128 else {
                fail()
                throw UnlockPipeError.invalidStream
            }
            guard !data.isEmpty else { return }
            try await withCheckedThrowingContinuation { continuation in
                queuedBytes += data.count
                writes.append(Write(data: data, completion: continuation))
                flush()
            }
        } onCancel: { Task { @MainActor in self.close() } }
    }

    func receive(_ bytes: Data) {
        guard ready, failure == nil, bytes.count <= Self.windowSize - input.count - consumed else {
            fail()
            return
        }
        input.append(bytes)
        if let reader {
            self.reader = nil
            reader.continuation.resume(returning: consume(reader.maximum))
        }
    }

    private func consume(_ maximum: Int) -> Data {
        let count = min(maximum, input.count)
        let result = Data(input.prefix(count))
        input.removeFirst(count)
        consumed += count
        if consumed >= Self.chunkSize {
            let grant = consumed
            consumed = 0
            channel?.grantUnlockCredit(id: id, bytes: grant)
        }
        return result
    }

    func credit(_ bytes: Int) {
        guard ready, failure == nil, bytes > 0, bytes <= outstanding else {
            fail()
            return
        }
        outstanding -= bytes
        flush()
    }

    private func flush() {
        while let first = writes.first, failure == nil, outstanding < Self.windowSize {
            let count = min(first.data.count, Self.chunkSize, Self.windowSize - outstanding)
            let packet = Data(first.data.prefix(count))
            queuedBytes -= count
            outstanding += count
            if count == first.data.count {
                writes.removeFirst()
                first.completion.resume()
            } else {
                writes[0].data.removeFirst(count)
            }
            channel?.sendUnlockBytes(id: id, data: packet)
        }
    }

    func close(_ reason: UnlockPipeError = .ended) {
        guard failure == nil else { return }
        channel?.finishUnlockPipe(self, reason: reason)
        terminate(reason, notify: false)
    }

    private func fail() {
        channel?.finishUnlockPipe(self, reason: .invalidStream)
        terminate(.invalidStream, notify: true)
    }

    func terminate(_ reason: UnlockPipeError, notify: Bool) {
        guard failure == nil else { return }
        failure = reason
        channel = nil
        let callback = onFailure
        onFailure = nil
        opening?.resume(throwing: reason)
        opening = nil
        reader?.continuation.resume(throwing: reason)
        reader = nil
        for write in writes { write.completion.resume(throwing: reason) }
        writes.removeAll()
        queuedBytes = 0
        // RFB may send its account-authentication result and FIN together.
        // Only orderly service EOF preserves those last bytes for the reader.
        if reason != .serviceClosed || !notify { input = Data() }
        if notify { callback?(reason) }
    }
}
