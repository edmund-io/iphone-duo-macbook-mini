import SwiftUI
import UIKit

struct KeyboardDeck: View {
    let mode: KeyboardMode
    let send: (InputAction) -> Void
    var openSettings: () -> Void = {}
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
        let gap = max(1, size.width * 0.0054)
        let keyHeight = max(1, (size.height - 5 * gap) / 6)
        return VStack(spacing: gap) {
            ForEach(rows.indices, id: \.self) { index in
                row(rows[index], width: size.width, height: keyHeight, gap: gap, physical: true)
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
                punctuation(.special(",", 43), height)
                button(.spaceKey, physical: false, height: height)
                punctuation(.special(".", 47), height)
                button(.returnKey, physical: false, height: height).frame(width: size.width * 0.17)
            }
        }
        .frame(width: size.width)
    }

    private func punctuation(_ key: DeckKey, _ height: CGFloat) -> some View {
        button(key, physical: false, height: height)
            .frame(width: max(20, min(42, height * 1.1)))
    }

    private func textRow(_ characters: [Character], width: CGFloat, height: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            ForEach(characters.indices, id: \.self) { index in
                let symbol = String(characters[index])
                let flags = modifiers
                cap(symbol, label: symbol, height: height, active: false, physical: false, timing: DeckKey.printableTiming(flags)) {
                    send(DeckKey.action(for: symbol, modifiers: flags))
                    modifiers.subtract(flags)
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
        let flags = modifiers
        let capsAtStart = caps
        let letter = key.label.count == 1 && key.label.first?.isLetter == true
        var title = key.label
        if !physical {
            if flags.contains(.shift) { title = key.shifted ?? title }
            if letter { title = caps != flags.contains(.shift) ? title.uppercased() : title.lowercased() }
            if case .key(49) = key.action { title = "space" }
        }
        let active: Bool
        switch key.action {
        case .modifier(let flag): active = flags.contains(flag)
        case .caps: active = caps
        case .function: active = functionKeys
        default: active = false
        }
        return cap(title, label: key.spoken ?? key.label, height: height, active: active,
                   physical: physical, key: key, timing: key.timing(flags)) {
            press(key, flags: flags, capsAtStart: capsAtStart)
        }
    }

    private func cap(_ title: String, label: String, height: CGFloat, active: Bool,
                     physical: Bool, key: DeckKey? = nil, timing: KeyPress.Timing = .up,
                     action: @escaping () -> Void) -> some View {
        DeckCap(title: title, label: label, height: height, selected: active, physical: physical,
                key: key, timing: timing, activate: action)
    }

    private func press(_ key: DeckKey, flags: KeyModifiers, capsAtStart: Bool) {
        switch key.action {
        case .modifier(let flag):
            if modifiers.contains(flag) { modifiers.remove(flag) } else { modifiers.insert(flag) }
        case .caps: caps.toggle()
        case .function: functionKeys.toggle()
        case .arrows: break
        case .settings: openSettings()
        case .media(let media): send(.media(media)); modifiers.subtract(flags)
        case .key(let code), .chord(let code, _):
            var outputFlags = flags
            if case let .chord(_, required) = key.action { outputFlags.formUnion(required) }
            if capsAtStart, key.label.count == 1, key.label.first?.isLetter == true { outputFlags.formSymmetricDifference(.shift) }
            send(.key(code: code, modifiers: outputFlags))
            modifiers.subtract(flags)
        }
    }
}

private struct DeckCap: View {
    let title: String
    let label: String
    let height: CGFloat
    let selected: Bool
    let physical: Bool
    let key: DeckKey?
    let timing: KeyPress.Timing
    let activate: () -> Void
    @State private var touching = false

    var body: some View {
        let depressed = touching || selected
        let shape = RoundedRectangle(cornerRadius: physical ? height * 0.12 : 6, style: .continuous)
        let dark = Color(red: 0.13, green: 0.13, blue: 0.14)
        ZStack {
            if physical, let key {
                physicalLegend(key)
            } else {
                Text(title)
                    .font(.system(size: min(20, max(8, height * (title.count > 2 ? 0.37 : 0.48)))))
                    .padding(.horizontal, 1)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.55)
        .foregroundStyle(physical ? .white.opacity(0.93) : depressed ? .white : dark)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background {
            if physical {
                shape.fill(LinearGradient(colors: depressed ? [Color(white: 0.29), Color(white: 0.24)] :
                                            [Color(white: 0.19), Color(white: 0.135)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                shape.fill(depressed ? Color(red: 0.24, green: 0.36, blue: 0.49) : Color(white: 0.96))
            }
        }
        .overlay(shape.strokeBorder(physical ? .white.opacity(0.115) : .black.opacity(0.13), lineWidth: 0.65))
        .shadow(color: .black.opacity(touching ? 0 : physical ? 0.82 : 0.20), radius: 0.4, y: 0.75)
        .accessibilityHidden(true)
        .overlay {
            KeyTouchTarget(label: label, selected: selected, timing: timing, highlight: { touching = $0 },
                           activate: activate)
        }
    }

    @ViewBuilder
    private func physicalLegend(_ key: DeckKey) -> some View {
        let small = height * 0.205
        let inset = height * 0.12
        switch key.action {
        case .settings:
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.12), Color(white: 0.18)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(.black.opacity(0.8), lineWidth: 0.9))
                .overlay(Circle().inset(by: 1).stroke(.white.opacity(0.11), lineWidth: 0.5))
                .frame(width: height * 0.64, height: height * 0.64)
        case .modifier(let flag) where flag != .shift:
            VStack(alignment: .leading, spacing: 0) {
                Text(key.label).font(.system(size: height * 0.31))
                Spacer(minLength: 0)
                Text(label.lowercased()).font(.system(size: small))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(inset)
        case .function:
            HStack(alignment: .bottom, spacing: 2) {
                Image(systemName: "globe").font(.system(size: height * 0.29))
                Text("fn").font(.system(size: small))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(inset)
        case .modifier, .caps, .key(36), .key(48), .key(51), .key(53):
            let trailing = label == "Right Shift" || title == "return" || title == "delete"
            Text(title == "⇧" ? "shift" : title)
                .font(.system(size: height * 0.235))
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: trailing ? .bottomTrailing : .bottomLeading)
                .padding(inset)
        default:
            if let icon = key.symbol, let legend = key.functionLegend {
                VStack(spacing: height * 0.065) {
                    Image(systemName: icon).font(.system(size: height * 0.28))
                    Text(legend).font(.system(size: height * 0.16))
                }
            } else if let alt = key.shifted, alt != title {
                VStack(spacing: height * 0.04) {
                    Text(alt).font(.system(size: height * 0.245))
                    Text(title).font(.system(size: height * 0.34))
                }
            } else {
                Text(title).font(.system(size: min(21, height * (title.count > 1 ? 0.27 : 0.37))))
            }
        }
    }
}

/// The control owns the complete touch sequence. SwiftUI redraws and accessibility
/// activation do not synthesize a second key when a finger lifts.
private struct KeyTouchTarget: UIViewRepresentable {
    let label: String
    let selected: Bool
    let timing: KeyPress.Timing
    let highlight: (Bool) -> Void
    let activate: () -> Void

    func makeUIView(context: Context) -> Control { Control(frame: .zero) }

    func updateUIView(_ view: Control, context: Context) {
        view.isAccessibilityElement = true
        view.accessibilityLabel = label
        view.accessibilityTraits = selected ? [.button, .selected] : .button
        view.timing = timing
        view.highlight = highlight
        view.activate = activate
    }

    final class Control: UIControl {
        var timing = KeyPress.Timing.up
        var highlight: (Bool) -> Void = { _ in }
        var activate: () -> Void = {}
        private var press = KeyPress()
        private var latchedAction: (() -> Void)?

        override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            latchedAction = activate
            let fire = press.begin(timing)
            highlight(press.isHighlighted)
            if fire { latchedAction?() }
            return true
        }

        override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            press.move(inside: bounds.contains(touch.location(in: self)))
            highlight(press.isHighlighted)
            return true
        }

        override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
            let fire = press.end(inside: touch.map { bounds.contains($0.location(in: self)) } ?? false)
            let action = latchedAction
            latchedAction = nil
            highlight(false)
            if fire { action?() }
        }

        override func cancelTracking(with event: UIEvent?) {
            press.cancel()
            latchedAction = nil
            highlight(false)
        }

        override func accessibilityActivate() -> Bool {
            activate()
            return true
        }
    }
}
