import Foundation

enum ScrollPhase: String, Codable {
    case began, changed, ended, cancelled
}

struct KeyModifiers: OptionSet, Codable, Equatable {
    let rawValue: UInt8
    static let shift = Self(rawValue: 1)
    static let control = Self(rawValue: 2)
    static let option = Self(rawValue: 4)
    static let command = Self(rawValue: 8)
}

enum MediaKey: String, Codable {
    case brightnessDown, brightnessUp, previous, playPause, next, mute, volumeDown, volumeUp
}

enum MacNavigation: String, Codable, CaseIterable {
    case spaceLeft, spaceRight, missionControl, appWindows
}

/// Position within the captured display, from its top-left (0, 0) to bottom-right (1, 1).
struct DesktopPoint: Codable, Equatable {
    let x: Double
    let y: Double
}

enum DesktopPointerEvent: Codable, Equatable {
    case click(count: Int)
    case rightClick, dragBegin, dragMove, dragEnd
    case scroll(dx: Double, dy: Double, phase: ScrollPhase)
}

enum InputAction: Codable, Equatable {
    case move(dx: Double, dy: Double)
    case click(count: Int)
    case rightClick, dragBegin, dragEnd
    case scroll(dx: Double, dy: Double, phase: ScrollPhase? = nil)
    case releaseAll
    case key(code: UInt16, modifiers: KeyModifiers)
    case text(String)
    case media(MediaKey)
    case navigation(MacNavigation)
    case desktop(DesktopPointerEvent, at: DesktopPoint)
}

enum RemoteWakeState: String, Codable {
    case waking, ready, locked, unavailable
}

enum DesktopNoticeReason: String, Codable, CaseIterable {
    case locked, displayAsleep, noDisplay

    // Older companions used only these notice strings. Keep mixed-version pairs usable.
    var legacyMessage: String {
        switch self {
        case .locked: "Unlock your Mac to resume screen sharing."
        case .displayAsleep: "The Mac display is asleep. Wake it to resume sharing."
        case .noDisplay: "Connect or wake a display on your Mac to resume sharing."
        }
    }

    init?(legacyMessage: String?) {
        guard let legacyMessage, let match = Self.allCases.first(where: { $0.legacyMessage == legacyMessage }) else { return nil }
        self = match
    }
}

enum ControlMessage: Codable, Equatable {
    case hello(device: String)
    case welcome(mac: String, directTouch: Bool? = nil, wakeDisplay: Bool? = nil, navigation: Bool? = nil)
    case wakeDisplay
    case wakeStatus(state: RemoteWakeState)
    case setViewing(Bool)
    case input(InputAction)
    case notice(String?, reason: DesktopNoticeReason? = nil)
    case streamPaused
    case requestKeyframe
    case ping, pong
}
