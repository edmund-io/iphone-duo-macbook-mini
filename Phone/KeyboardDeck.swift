import SwiftUI

struct KeyboardDeck: View {
    let mode: KeyboardMode
    let send: (InputAction) -> Void
    @State private var modifiers: KeyModifiers = []
    @State private var caps = false
    @State private var functionKeys = false
    @State private var symbols = false
    @State private var moreSymbols = false

    var body: some View {
        GeometryReader { geometry in
            if mode == .mobile {
                mobile(size: geometry.size)
            } else {
                physical(size: geometry.size)
            }
        }
        .onChange(of: mode) { modifiers = []; caps = false; symbols = false; moreSymbols = false }
    }

    private func physical(size: CGSize) -> some View {
        let rows = [DeckKey.functionRow(media: !functionKeys)] + DeckKey.physicalRows
        let gap = max(2, min(4.5, size.width / 160))
        let keyHeight = max(1, (size.height - 5 * gap) / 5.77)
        return VStack(spacing: gap) {
            ForEach(rows.indices, id: \.self) { index in
                row(rows[index], width: size.width, height: index == 0 ? keyHeight * 0.77 : keyHeight, gap: gap, physical: true)
            }
        }
    }

    private func mobile(size: CGSize) -> some View {
        let gap = max(2, min(5, size.width / 130))
        let height = max(1, (size.height - 4 * gap) / 4.76)
        let shortcuts: [DeckKey] = [.special("esc", 53), .special("tab", 48), .controlKey, .optionKey, .commandKey,
                                    .special("←", 123, 1, "Left arrow"), .special("↑", 126, 1, "Up arrow"),
                                    .special("↓", 125, 1, "Down arrow"), .special("→", 124, 1, "Right arrow")]
        let letters = Array(DeckKey.rows[1].prefix(10))
        let second = Array(DeckKey.rows[2].prefix(9))
        let third = Array(DeckKey.rows[3].prefix(7))
        return VStack(spacing: gap) {
            row(shortcuts, width: size.width, height: height * 0.76, gap: gap, physical: false)
            if symbols {
                textRow(Array(moreSymbols ? "[]{}#%^*+=" : "1234567890"), width: size.width, height: height, gap: gap)
                textRow(Array(moreSymbols ? "_\\|~<>€£¥•" : "-/:;()$&@\""), width: size.width, height: height, gap: gap)
                HStack(spacing: gap) {
                    cap(moreSymbols ? "123" : "#+=", label: moreSymbols ? "Numbers" : "More symbols",
                        height: height, active: false, physical: false) { moreSymbols.toggle() }
                        .frame(width: size.width * 0.13)
                    textRow(Array(moreSymbols ? "`?!'.," : ".,?!'"), width: size.width * 0.71 - gap * 2, height: height, gap: gap)
                    button(.deleteKey, physical: false, height: height)
                }
            } else {
                row(letters, width: size.width, height: height, gap: gap, physical: false)
                row(second, width: size.width * 0.91, height: height, gap: gap, physical: false)
                row([.modifier("⇧", .shift, 1.45, "Shift")] + third + [.special("⌫", 51, 1.45, "Delete")],
                    width: size.width, height: height, gap: gap, physical: false)
            }
            HStack(spacing: gap) {
                cap(symbols ? "ABC" : "123", label: symbols ? "Letters" : "Numbers and symbols", height: height,
                    active: symbols, physical: false) { symbols.toggle(); moreSymbols = false }
                    .frame(width: size.width * 0.14)
                punctuation(",", .special(",", 43), height)
                cap("space", label: "Space", height: height, active: false, physical: false) { press(.spaceKey) }
                punctuation(".", .special(".", 47), height)
                button(.returnKey, physical: false, height: height).frame(width: size.width * 0.17)
            }
        }
        .frame(width: size.width)
    }

    private func punctuation(_ char: String, _ key: DeckKey, _ height: CGFloat) -> some View {
        cap(char, label: char, height: height, active: false, physical: false) { press(key) }
            .frame(width: max(20, min(42, height * 1.1)))
    }

    private func textRow(_ characters: [Character], width: CGFloat, height: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            ForEach(characters.indices, id: \.self) { index in
                let symbol = String(characters[index])
                cap(symbol, label: symbol, height: height, active: false, physical: false) {
                    send(DeckKey.action(for: symbol, modifiers: modifiers))
                    modifiers = []
                }
            }
        }.frame(width: width)
    }

    private func row(_ keys: [DeckKey], width: CGFloat, height: CGFloat, gap: CGFloat, physical: Bool) -> some View {
        let units = keys.map(\.units).reduce(0, +)
        let unit = max(1, (width - CGFloat(keys.count - 1) * gap) / units)
        return HStack(spacing: gap) {
            ForEach(keys.indices, id: \.self) { index in
                let key = keys[index]
                if case .arrows = key.action {
                    arrows(height: height).frame(width: unit * key.units)
                } else {
                    button(key, physical: physical, height: height).frame(width: unit * key.units)
                }
            }
        }
    }

    private func arrows(height: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            button(.special("←", 123, 1, "Left arrow"), physical: true, height: height * 0.49)
            VStack(spacing: 1) {
                button(.special("↑", 126, 1, "Up arrow"), physical: true, height: height * 0.49)
                button(.special("↓", 125, 1, "Down arrow"), physical: true, height: height * 0.49)
            }
            button(.special("→", 124, 1, "Right arrow"), physical: true, height: height * 0.49)
        }
    }

    private func button(_ key: DeckKey, physical: Bool, height: CGFloat) -> some View {
        let letter = key.label.count == 1 && key.label.first?.isLetter == true
        var title = modifiers.contains(.shift) ? (key.shifted ?? key.label) : key.label
        if letter && !physical { title = caps != modifiers.contains(.shift) ? title.uppercased() : title.lowercased() }
        let active: Bool
        switch key.action {
        case .modifier(let flag): active = modifiers.contains(flag)
        case .caps: active = caps
        case .function: active = functionKeys
        default: active = false
        }
        return cap(title, label: key.spoken ?? key.label, height: height, active: active, physical: physical,
                   symbol: key.symbol, alternate: physical && !letter && !modifiers.contains(.shift) ? key.shifted : nil) {
            press(key)
        }
    }

    private func cap(_ title: String, label: String, height: CGFloat, active: Bool,
                     physical: Bool, symbol: String? = nil, alternate: String? = nil,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                if let alternate { Text(alternate).font(.system(size: min(9.5, height * 0.25), weight: .medium)) }
                if let symbol { Image(systemName: symbol) }
                else { Text(title).lineLimit(1).minimumScaleFactor(0.55) }
            }
            .font(.system(size: min(physical ? 17 : 20, max(8, height * (title.count > 2 ? 0.37 : 0.48))),
                          weight: physical ? .medium : .regular))
            .padding(.horizontal, 1)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(KeycapStyle(physical: physical, selected: active))
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func press(_ key: DeckKey) {
        switch key.action {
        case .modifier(let flag):
            if modifiers.contains(flag) { modifiers.remove(flag) } else { modifiers.insert(flag) }
        case .caps: caps.toggle()
        case .function: functionKeys.toggle()
        case .arrows: break
        case .media(let media): send(.media(media)); modifiers = []
        case .key(let code), .chord(let code, _):
            var flags = modifiers
            if case let .chord(_, required) = key.action { flags.formUnion(required) }
            if caps, key.label.count == 1, key.label.first?.isLetter == true { flags.formSymmetricDifference(.shift) }
            send(.key(code: code, modifiers: flags))
            modifiers = []
        }
    }
}

private struct KeycapStyle: ButtonStyle {
    let physical: Bool
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        let dark = Color(red: 0.128, green: 0.135, blue: 0.148)
        let light = Color(red: 0.951, green: 0.955, blue: 0.965)
        let depressed = selected || configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: physical ? 4.8 : 6, style: .continuous)
        return configuration.label
            .foregroundStyle(physical || depressed ? Color.white : dark)
            .background(depressed ? Color(red: 0.24, green: 0.36, blue: 0.49) : physical ? dark : light, in: shape)
            .overlay(shape.strokeBorder(physical ? Color.white.opacity(0.1) : Color.black.opacity(0.13), lineWidth: 0.7))
            .shadow(color: .black.opacity(configuration.isPressed ? 0 : 0.20), radius: 0.35, y: 0.9)
    }
}
