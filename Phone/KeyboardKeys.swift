import Foundation

enum KeyboardMode: String, CaseIterable {
    case mobile = "Mobile"
    case macBook = "MacBook"
}

struct DeckKey {
    enum Action {
        case key(UInt16), chord(UInt16, KeyModifiers), media(MediaKey), modifier(KeyModifiers)
        case caps, function, arrows
    }

    let label: String
    var shifted: String? = nil
    var units: CGFloat = 1
    let action: Action
    var spoken: String? = nil
    var symbol: String? = nil

    static func special(_ label: String, _ code: UInt16, _ units: CGFloat = 1, _ spoken: String? = nil) -> Self {
        Self(label: label, units: units, action: .key(code), spoken: spoken)
    }

    static func modifier(_ label: String, _ flag: KeyModifiers, _ units: CGFloat, _ name: String) -> Self {
        Self(label: label, units: units, action: .modifier(flag), spoken: name)
    }

    // Apple virtual key codes for an ANSI keyboard. The Mac interprets these as physical keys.
    static let rows: [[Self]] = [
        row("1 2 3 4 5 6 7 8 9 0 - =", shifted: "! @ # $ % ^ & * ( ) _ +", codes: [18,19,20,21,23,22,26,28,25,29,27,24]),
        row("Q W E R T Y U I O P [ ]", shifted: "Q W E R T Y U I O P { }", codes: [12,13,14,15,17,16,32,34,31,35,33,30]),
        row("A S D F G H J K L ; '", shifted: "A S D F G H J K L : \"", codes: [0,1,2,3,5,4,38,40,37,41,39]),
        row("Z X C V B N M , . /", shifted: "Z X C V B N M < > ?", codes: [6,7,8,9,11,45,46,43,47,44])
    ]

    private static func row(_ labels: String, shifted: String, codes: [UInt16]) -> [Self] {
        let labels = labels.split(separator: " ")
        let shifted = shifted.split(separator: " ")
        return codes.indices.map { Self(label: String(labels[$0]), shifted: String(shifted[$0]), action: .key(codes[$0])) }
    }

    static let returnKey = Self.special("return", 36, 1.95)
    static let deleteKey = Self.special("delete", 51, 1.8, "Delete")
    static let spaceKey = Self.special("", 49, 5.5, "Space")
    static let shiftKey = Self.modifier("⇧", .shift, 2.05, "Shift")
    static let commandKey = Self.modifier("⌘", .command, 1.35, "Command")
    static let optionKey = Self.modifier("⌥", .option, 1.05, "Option")
    static let controlKey = Self.modifier("⌃", .control, 1.05, "Control")
    static let capsKey = Self(label: "caps lock", units: 1.8, action: .caps)
    static let fnKey = Self(label: "fn", action: .function, spoken: "Switch media and function keys")

    static let physicalRows: [[Self]] = [
        [Self(label: "`", shifted: "~", action: .key(50))] + rows[0] + [deleteKey],
        [Self.special("tab",48,1.5)] + rows[1] + [Self(label: "\\", shifted: "|", units: 1.45, action: .key(42))],
        [capsKey] + rows[2] + [returnKey],
        [shiftKey] + rows[3] + [Self.modifier("⇧", .shift, 2.5, "Right Shift")],
        [fnKey, controlKey, optionKey, commandKey, spaceKey, commandKey, optionKey, Self(label: "", units: 3, action: .arrows)]
    ]

    static func action(for symbol: String, modifiers: KeyModifiers) -> InputAction {
        guard !modifiers.isEmpty else { return .text(symbol) }
        for key in physicalRows.joined() {
            guard case .key(let code) = key.action else { continue }
            if key.label == symbol { return .key(code: code, modifiers: modifiers) }
            if key.shifted == symbol { return .key(code: code, modifiers: modifiers.union(.shift)) }
        }
        return .text(symbol)
    }

    static func functionRow(media: Bool) -> [Self] {
        let esc = Self.special("esc",53,1.2,"Escape")
        let codes: [UInt16] = [122,120,99,118,96,97,98,100,101,109,103,111]
        if !media { return [esc] + codes.enumerated().map { Self.special("F" + String($0.offset + 1), $0.element) } }
        func mediaKey(_ symbol: String, _ action: MediaKey, _ label: String) -> Self {
            Self(label: label, action: .media(action), spoken: label, symbol: symbol)
        }
        return [esc, mediaKey("sun.min", .brightnessDown, "Brightness down"),
                mediaKey("sun.max", .brightnessUp, "Brightness up"),
                Self(label: "Mission Control", action: .chord(126, .control), symbol: "rectangle.3.group"),
                Self(label: "Spotlight", action: .chord(49, .command), symbol: "magnifyingglass"),
                Self.special("F5", 96), Self.special("F6", 97),
                mediaKey("backward.end.fill", .previous, "Previous"), mediaKey("playpause.fill", .playPause, "Play or pause"),
                mediaKey("forward.end.fill", .next, "Next"), mediaKey("speaker.slash.fill", .mute, "Mute"),
                mediaKey("speaker.wave.1.fill", .volumeDown, "Volume down"), mediaKey("speaker.wave.3.fill", .volumeUp, "Volume up")]
    }
}
