import Foundation
import Network

extension SessionCheck {
    @MainActor
    static func checkUnlockPipes() async throws {
        let key = try DuoNetwork.newKey()
        let params = DuoNetwork.parameters(key: key)
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: params)
        let host = HostTransport()
        var admitted: UnlockPipe?
        var nextRequest: (UnlockPipe) -> Void = { $0.close(.notLocked) }
        var welcomed = false
        host.onMessage = { message in
            if case .hello = message { host.send(.welcome(mac: "Test", consoleUnlock: true)) }
        }
        host.onUnlockRequest = { pipe in
            admitted = pipe
            nextRequest(pipe)
        }
        try host.start(key: key, listenerOverride: listener)
        defer { host.stop() }
        try await wait("unlock listener") { if case .ready = listener.state { true } else { false } }
        guard let port = listener.port else { throw DesktopVideoError("Missing test port.") }
        func phone() -> PeerChannel {
            PeerChannel(NWConnection(host: .ipv4(.loopback), port: port, using: DuoNetwork.parameters(key: key)))
        }
        let premature = phone()
        var rejected = false
        premature.onReady = { premature.send(.openUnlock(id: 1)) }
        premature.onClose = { _ in rejected = true }
        premature.start()
        try await wait("rejecting an unlock before hello") { rejected }
        guard admitted == nil else { throw DesktopVideoError("Unlock was admitted before hello.") }

        let client = phone()
        client.onReady = { client.send(.hello(device: "Duo")) }
        client.onControl = { msg in welcomed = (msg == .welcome(mac: "Test", consoleUnlock: true)) }
        client.start()
        defer { client.close() }
        let deadline = Task {
            try await Task.sleep(for: .seconds(20))
            client.close("Unlock regression timed out.")
        }
        defer { deadline.cancel() }
        try await wait("unlock capability") { welcomed }
        do {
            _ = try await client.openUnlockPipe()
            throw DesktopVideoError("An unavailable console opened.")
        } catch UnlockPipeError.notLocked {}

        var relay: ConsoleUnlockRelay?
        // Use a local stand-in for Screen Sharing, without contacting the machine's real service.
        let plain = NWParameters.tcp
        plain.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let service = try NWListener(using: plain)
        let request = Data("test request".utf8), answer = Data("final service response".utf8)
        var serviceSocket: NWConnection?
        service.newConnectionHandler = { socket in
            MainActor.assumeIsolated {
                serviceSocket = socket
                socket.start(queue: .main)
                socket.receive(minimumIncompleteLength: request.count, maximumLength: request.count) { bytes, _, _, _ in
                    guard bytes == request else { socket.cancel(); return }
                    socket.send(content: answer, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
                }
            }
        }
        service.start(queue: .main)
        defer { service.cancel(); serviceSocket?.cancel() }
        try await wait("test port ready") { if case .ready = service.state { true } else { false } }
        guard let servicePort = service.port else { throw DesktopVideoError("Missing service test port.") }
        nextRequest = { pipe in
            let socket = NWConnection(host: .ipv4(.loopback), port: servicePort, using: .tcp)
            let bridge = ConsoleUnlockRelay(pipe: pipe, localService: socket)
            relay = bridge
            bridge.start()
        }
        let bridged = try await client.openUnlockPipe()
        var sawEOF = false
        bridged.onFailure = { sawEOF = ($0 as? UnlockPipeError == .serviceClosed) }
        try await bridged.write(request)
        try await wait("local service EOF") { sawEOF }
        var finalBytes = Data()
        do {
            while true { finalBytes.append(try await bridged.read(maximum: 3)) }
        } catch UnlockPipeError.serviceClosed {}
        guard finalBytes == answer else { throw DesktopVideoError("Lost service response before EOF.") }

        service.cancel()
        try await wait("test port closed") { if case .cancelled = service.state { true } else { false } }
        do {
            _ = try await client.openUnlockPipe()
            throw DesktopVideoError("Screen Sharing opened on a closed socket.")
        } catch UnlockPipeError.serviceUnavailable {}
        relay?.stop()

        admitted = nil
        var cancelledOpen = false
        nextRequest = { pipe in pipe.onFailure = { _ in cancelledOpen = true } }
        let opening = Task { try await client.openUnlockPipe() }
        try await wait("pending unlock before user cancels") { admitted != nil }
        opening.cancel()
        if case .success = await opening.result { throw DesktopVideoError("A cancelled unlock opened.") }
        try await wait("cancelled open notified the Mac") { cancelledOpen }

        nextRequest = { $0.accept() }
        let outgoing = try await client.openUnlockPipe()
        guard let incoming = admitted else { throw DesktopVideoError("Missing host pipe.") }
        do {
            _ = try await client.openUnlockPipe()
            throw DesktopVideoError("A second concurrent pipe opened.")
        } catch UnlockPipeError.busy {}

        // The sink deliberately withholds credit. Only one bounded window can reach it.
        let chunk = Data((0..<UnlockPipe.chunkSize).map { UInt8(truncatingIfNeeded: $0) })
        let window = Data(repeating: 5, count: UnlockPipe.windowSize)
        var sentFirst = false
        var sentLast = false
        let sending = Task {
            try await outgoing.write(window)
            sentFirst = true
            try await outgoing.write(chunk)
            sentLast = true
        }
        try await wait("sending a full unlock window") { sentFirst }
        guard !sentLast else { throw DesktopVideoError("Screen Sharing did not wait for credit.") }
        var received = Data()
        while received.count < window.count + chunk.count {
            received.append(try await incoming.read(maximum: 9113))
        }
        try await sending.value
        guard received == window + chunk else { throw DesktopVideoError("Unlock bytes changed order.") }
        try await incoming.write(chunk)
        var reply = Data()
        while reply.count < chunk.count { reply.append(try await outgoing.read(maximum: 4096)) }
        guard reply == chunk else { throw DesktopVideoError("Reverse unlock bytes changed order.") }

        var peerEnded = false
        incoming.onFailure = { _ in peerEnded = true }
        let pendingRead = Task { try await incoming.read(maximum: 11) }
        outgoing.close()
        do {
            _ = try await pendingRead.value
            throw DesktopVideoError("A closed pipe continued reading.")
        } catch UnlockPipeError.ended {}
        try await wait("unlock end callback") { peerEnded }

        let reopened = try await client.openUnlockPipe()
        var lostConnection = false
        reopened.onFailure = { error in lostConnection = (error as? UnlockPipeError) == .disconnected }
        client.close()
        guard lostConnection else { throw DesktopVideoError("Pairing disconnect left an unlock stream open.") }
        print("Verified authenticated unlock negotiation, refused service, bounded duplex transfer, cancellation and disconnect.")
    }
}
