import Foundation
import Network

/// Relays the paired byte stream to macOS Screen Sharing on the same Mac.
/// The service, including its account access list, owns authentication and the locked console.
@MainActor
final class ConsoleUnlockRelay {
    private let pipe: UnlockPipe
    private let service: NWConnection
    private var forwarding: Task<Void, Never>?
    private var openingDeadline: Task<Void, Never>?
    private var connected = false
    private var stopped = false
    var onStop: (() -> Void)?

    init(pipe: UnlockPipe, localService: NWConnection = NWConnection(host: .ipv4(.loopback), port: 5900, using: .tcp)) {
        self.pipe = pipe
        self.service = localService
    }

    func start() {
        pipe.onFailure = { [weak self] _ in self?.stop() }
        service.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, !self.stopped else { return }
                switch state {
                case .ready:
                    self.openingDeadline?.cancel()
                    self.connected = true
                    self.pipe.accept()
                    self.readService()
                    self.forwarding = Task { await self.writeService() }
                case .waiting, .failed, .cancelled:
                    self.stop(self.connected ? .ended : .serviceUnavailable)
                default: break
                }
            }
        }
        openingDeadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            self?.stop(.serviceUnavailable)
        }
        service.start(queue: .main)
    }

    func stop(_ reason: UnlockPipeError = .ended) {
        guard !stopped else { return }
        stopped = true
        openingDeadline?.cancel()
        forwarding?.cancel()
        forwarding = nil
        service.stateUpdateHandler = nil
        service.cancel()
        pipe.close(reason)
        onStop?()
        onStop = nil
    }

    private func readService() {
        guard !stopped else { return }
        service.receive(minimumIncompleteLength: 1, maximumLength: UnlockPipe.chunkSize) { [weak self] data, _, ended, error in
            Task { @MainActor in
                guard let self, !self.stopped else { return }
                do {
                    if let data, !data.isEmpty { try await self.pipe.write(data) }
                    if ended || error != nil { self.stop(ended && error == nil ? .serviceClosed : .ended) }
                    else { self.readService() }
                } catch { self.stop() }
            }
        }
    }

    private func writeService() async {
        do {
            while !stopped {
                let bytes = try await pipe.read(maximum: UnlockPipe.chunkSize)
                guard !stopped else { return }
                try await withCheckedThrowingContinuation { (sent: CheckedContinuation<Void, Error>) in
                    service.send(content: bytes, completion: .contentProcessed { error in
                        if let error { sent.resume(throwing: error) }
                        else { sent.resume() }
                    })
                }
            }
        } catch { stop() }
    }
}
