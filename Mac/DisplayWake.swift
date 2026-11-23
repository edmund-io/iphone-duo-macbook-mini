import CoreGraphics
import IOKit.pwr_mgt

struct DesktopAvailability: Equatable {
    var onConsole = false
    var locked = false
    var systemSleeping = false
    var displaySleeping = false
    var hasDisplay = false

    var canListen: Bool { onConsole && !systemSleeping }
    var canStream: Bool { canListen && !locked && !displaySleeping && hasDisplay }

    func wakeStatus(pending: Bool) -> RemoteWakeState {
        guard canListen else { return .unavailable }
        if locked { return .locked }
        if canStream { return .ready }
        return pending ? .waking : .unavailable
    }
}

/// IOKit gives this activity the normal display-idle timeout. Reuse its ID
/// across requests and release it when the paired session ends.
struct DisplayWake {
    private var assertion = IOPMAssertionID(kIOPMNullAssertionID)

    mutating func request() -> Bool {
        IOPMAssertionDeclareUserActivity("Duo Remote display wake" as CFString,
                                         kIOPMUserActiveRemote, &assertion) == kIOReturnSuccess
    }

    mutating func release() {
        guard assertion != kIOPMNullAssertionID else { return }
        IOPMAssertionRelease(assertion)
        assertion = IOPMAssertionID(kIOPMNullAssertionID)
    }
}
