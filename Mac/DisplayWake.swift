import CoreGraphics
import IOKit.pwr_mgt

struct DesktopAvailability: Equatable {
    var onConsole = false
    var locked = false
    var systemSleeping = false
    var displaySleeping = false
    var hasDisplay = false

    var canListen: Bool { onConsole && !systemSleeping }
    var canStream: Bool { canListen && displayNotice == nil }

    var displayNotice: DesktopNoticeReason? {
        if locked { return .locked }
        if displaySleeping { return .displayAsleep }
        if !hasDisplay { return .noDisplay }
        return nil
    }

    func wakeStatus(pending: Bool) -> RemoteWakeState {
        guard canListen else { return .unavailable }
        switch displayNotice {
        case .locked: return .locked
        case .displayAsleep: return pending ? .waking : .unavailable
        case .noDisplay: return .unavailable
        case nil: return .ready
        }
    }
}

/// IOKit gives this activity the normal display-idle timeout. Reuse its ID
/// across requests and release it when the paired session ends.
struct DisplayWake {
    private var assertion = IOPMAssertionID(kIOPMNullAssertionID)

    mutating func request() -> Bool {
        IOPMAssertionDeclareUserActivity("iPhone Duo MacBook Mini display wake" as CFString,
                                         kIOPMUserActiveRemote, &assertion) == kIOReturnSuccess
    }

    mutating func release() {
        guard assertion != kIOPMNullAssertionID else { return }
        IOPMAssertionRelease(assertion)
        assertion = IOPMAssertionID(kIOPMNullAssertionID)
    }
}
