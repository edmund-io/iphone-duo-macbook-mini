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

enum InputAction: Codable, Equatable {
    case move(dx: Double, dy: Double)
    case click(count: Int)
    case rightClick, dragBegin, dragEnd
    case scroll(dx: Double, dy: Double, phase: ScrollPhase? = nil)
    case releaseAll
    case key(code: UInt16, modifiers: KeyModifiers)
    case text(String)
    case media(MediaKey)
}

enum ControlMessage: Codable, Equatable {
    case hello(device: String)
    case welcome(mac: String)
    case setViewing(Bool)
    case input(InputAction)
    case notice(String?)
    case streamPaused
    case requestKeyframe
    case ping, pong
}
