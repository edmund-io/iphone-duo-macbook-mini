import AppKit
import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem

/// The keyboard deck and desktop stream must refer to the same display.
enum CompanionDisplay {
    static func preferredID() -> CGDirectDisplayID {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return CGMainDisplayID() }
        var active = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &active, &count) == .success else { return CGMainDisplayID() }
        return active.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 && CGDisplayIsAsleep($0) == 0 }
            ?? CGMainDisplayID()
    }
}

/// Only the authenticated, foreground viewing session may call this object.
@MainActor
final class MacInput {
    private let cursor: () -> CGPoint
    private let bounds: () -> CGRect
    private var displayBounds: CGRect
    private let brightness: DisplayBrightness?
    private let post: (CGEvent) -> Void
    private var lastPoint: CGPoint?
    private var lastMove: TimeInterval = 0
    private var dragging = false
    private var eventNumber: Int64 = 0
    private var scrollAnchor: CGPoint?
    private var scrollRemainder = CGPoint.zero

    init(cursor: @escaping () -> CGPoint = { CGEvent(source: nil)?.location ?? .zero },
         bounds: @escaping () -> CGRect = { CGDisplayBounds(CompanionDisplay.preferredID()) },
         brightness: DisplayBrightness? = .system,
         post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) {
        self.cursor = cursor
        self.bounds = bounds
        self.displayBounds = bounds()
        self.brightness = brightness
        self.post = post
    }

    func handle(_ action: InputAction) {
        switch action {
        case let .move(dx, dy):
            guard dx.isFinite, dy.isFinite else { return }
            let origin = currentPoint()
            let target = clamp(CGPoint(x: origin.x + dx, y: origin.y + dy))
            mouse(dragging ? .leftMouseDragged : .mouseMoved, at: target, from: origin)
        case let .click(count):
            click(at: currentPoint(), count: count)
        case .rightClick:
            click(at: currentPoint(), right: true)
        case .dragBegin:
            beginDrag(at: currentPoint())
        case .dragEnd:
            endDrag()
        case let .scroll(dx, dy, phase):
            scroll(dx, dy, phase: phase)
        case .releaseAll:
            releaseAll()
        case let .key(code, modifiers):
            guard code <= 127 else { return }
            key(code, modifiers: modifiers)
        case let .text(string):
            typeText(string)
        case let .media(key):
            media(key)
        case let .desktop(event, position):
            desktop(event, at: position)
        case let .navigation(action):
            navigate(action)
        }
    }

    private func navigate(_ action: MacNavigation) {
        // Finish a mouse gesture before macOS changes the desktop underneath it.
        releaseAll()
        // With separate Spaces, the display under the pointer receives the shortcut.
        let location = cursor()
        if !displayBounds.isEmpty && !displayBounds.contains(location) {
            mouse(.mouseMoved, at: CGPoint(x: displayBounds.midX, y: displayBounds.midY), from: location)
        }
        let arrow = switch action {
        case .spaceLeft: kVK_LeftArrow
        case .spaceRight: kVK_RightArrow
        case .missionControl: kVK_UpArrow
        case .appWindows: kVK_DownArrow
        }
        key(UInt16(arrow), modifiers: .control)
    }

    private func desktop(_ event: DesktopPointerEvent, at position: DesktopPoint) {
        guard (0...1).contains(position.x), (0...1).contains(position.y),
              displayBounds.width >= 1, displayBounds.height >= 1 else {
            if event == .dragEnd { endDrag() }
            if case let .scroll(_, _, phase) = event, phase == .ended || phase == .cancelled {
                finishScroll(.cancelled)
            }
            return
        }
        let point = CGPoint(x: displayBounds.minX + position.x * (displayBounds.width - 1),
                            y: displayBounds.minY + position.y * (displayBounds.height - 1))
        switch event {
        case .click(let count):
            guard (1...2).contains(count) else { return }
            placeCursor(at: point)
            click(at: point, count: count)
        case .rightClick:
            placeCursor(at: point)
            click(at: point, right: true)
        case .dragBegin:
            placeCursor(at: point)
            beginDrag(at: point)
        case .dragMove:
            guard dragging else { return }
            mouse(.leftMouseDragged, at: point, from: currentPoint())
        case .dragEnd:
            guard dragging else { return }
            mouse(.leftMouseUp, at: point)
            dragging = false
        case let .scroll(dx, dy, phase):
            guard dx.isFinite, dy.isFinite else { return }
            if phase == .began { placeCursor(at: point) }
            scroll(dx, dy, phase: phase, at: point)
        }
    }

    private func placeCursor(at point: CGPoint) {
        endDrag()
        let origin = currentPoint()
        if point != origin { mouse(.mouseMoved, at: point, from: origin) }
    }

    private func click(at point: CGPoint, count: Int = 1, right: Bool = false) {
        guard (1...2).contains(count) else { return }
        endDrag()
        eventNumber += 1
        let button: CGMouseButton = right ? .right : .left
        mouse(right ? .rightMouseDown : .leftMouseDown, at: point, button: button, count: count)
        mouse(right ? .rightMouseUp : .leftMouseUp, at: point, button: button, count: count)
    }

    private func beginDrag(at point: CGPoint) {
        guard !dragging else { return }
        eventNumber += 1
        mouse(.leftMouseDown, at: point)
        dragging = true
    }

    func updateDisplay() {
        releaseAll()
        displayBounds = bounds()
    }

    func releaseAll() {
        endDrag()
        finishScroll(.cancelled)
        lastPoint = nil
        scrollRemainder = .zero
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        let display = displayBounds
        return CGPoint(x: min(max(point.x, display.minX), max(display.minX, display.maxX - 1)),
                       y: min(max(point.y, display.minY), max(display.minY, display.maxY - 1)))
    }

    private func currentPoint() -> CGPoint {
        // A burst of fractional movements can arrive before WindowServer moves its cursor.
        if let lastPoint, dragging || ProcessInfo.processInfo.systemUptime - lastMove < 0.12 {
            return lastPoint
        }
        return clamp(cursor())
    }

    private func mouse(_ type: CGEventType, at point: CGPoint,
                       button: CGMouseButton = .left, count: Int = 1, from origin: CGPoint? = nil) {
        finishScroll(.cancelled)
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type,
                                  mouseCursorPosition: point, mouseButton: button) else { return }
        event.setIntegerValueField(.mouseEventNumber, value: eventNumber)
        event.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        if let origin {
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(point.x.rounded() - origin.x.rounded()))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(point.y.rounded() - origin.y.rounded()))
        }
        post(event)
        lastPoint = point
        lastMove = ProcessInfo.processInfo.systemUptime
    }

    private func endDrag() {
        guard dragging else { return }
        mouse(.leftMouseUp, at: currentPoint())
        dragging = false
    }

    private func scroll(_ dx: Double, _ dy: Double, phase: ScrollPhase?, at point: CGPoint? = nil) {
        guard !dragging, dx.isFinite, dy.isFinite else { return }
        switch phase {
        case .began:
            finishScroll(.cancelled)
            scrollAnchor = point ?? currentPoint()
            scrollRemainder = .zero
            wheel(x: 0, y: 0, phase: .began)
        case .changed, .ended, .cancelled:
            guard scrollAnchor != nil else { return }
        case nil:
            finishScroll(.cancelled)
        }
        if phase == .cancelled { finishScroll(.cancelled); return }
        let x = scrollRemainder.x + min(max(dx, -65_535), 65_535)
        let y = scrollRemainder.y + min(max(dy, -65_535), 65_535)
        let wheelX = Int32(x.rounded())
        let wheelY = Int32(y.rounded())
        scrollRemainder = CGPoint(x: x - Double(wheelX), y: y - Double(wheelY))
        if wheelX != 0 || wheelY != 0 {
            wheel(x: wheelX, y: wheelY, phase: phase == nil ? nil : .changed)
        }
        if phase == .ended { finishScroll(.ended) }
    }

    private func wheel(x: Int32, y: Int32, phase: CGScrollPhase?) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: y, wheel2: x, wheel3: 0) else { return }
        if let phase, let scrollAnchor {
            event.location = scrollAnchor
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        }
        post(event)
    }

    private func finishScroll(_ phase: CGScrollPhase) {
        guard scrollAnchor != nil else { return }
        wheel(x: 0, y: 0, phase: phase)
        scrollAnchor = nil
        scrollRemainder = .zero
    }

    private func key(_ code: UInt16, modifiers: KeyModifiers) {
        let mappings: [(KeyModifiers, CGEventFlags, Int)] = [
            (.command, .maskCommand, kVK_Command), (.control, .maskControl, kVK_Control),
            (.option, .maskAlternate, kVK_Option), (.shift, .maskShift, kVK_Shift)
        ]
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { return }
        var flags = CGEventFlags()
        var presses: [CGEvent] = []
        var releases: [CGEvent] = []
        // Pair every modifier with a release within this message. Dropping a session
        // between two phone gestures can never leave Command or Shift held down.
        for (modifier, flag, key) in mappings where modifiers.contains(modifier) {
            guard let press = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: true),
                  let release = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: false) else { return }
            press.type = .flagsChanged
            release.type = .flagsChanged
            release.flags = flags
            flags.insert(flag)
            press.flags = flags
            presses.append(press)
            releases.append(release)
        }
        if (kVK_LeftArrow...kVK_UpArrow).contains(Int(code)) {
            flags.formUnion([.maskNumericPad, .maskSecondaryFn])
        }
        down.flags = flags
        up.flags = flags
        for event in presses + [down, up] + releases.reversed() { post(event) }
    }

    private func typeText(_ text: String) {
        // Keep paste, dictation and composed characters independent of the Mac's key layout.
        guard text.utf8.count <= 65_536 else { return }
        for character in text {
            switch character {
            case "\n", "\r", "\r\n": key(UInt16(kVK_Return), modifiers: [])
            case "\t": key(UInt16(kVK_Tab), modifiers: [])
            default:
                let units = Array(String(character).utf16)
                guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                      let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { return }
                for event in [down, up] {
                    event.flags = []
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    post(event)
                }
            }
        }
    }

    private func media(_ key: MediaKey) {
        let code: Int32
        switch key {
        case .brightnessDown, .brightnessUp:
            let up = key == .brightnessUp
            if brightness?.step(up: up, on: CompanionDisplay.preferredID()) == true { return }
            code = up ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN
        case .previous: code = NX_KEYTYPE_PREVIOUS
        case .playPause: code = NX_KEYTYPE_PLAY
        case .next: code = NX_KEYTYPE_NEXT
        case .mute: code = NX_KEYTYPE_MUTE
        case .volumeDown: code = NX_KEYTYPE_SOUND_DOWN
        case .volumeUp: code = NX_KEYTYPE_SOUND_UP
        }
        for transition in [NX_KEYDOWN, NX_KEYUP] {
            let flags = UInt(transition) << 8
            let value = Int(code) << 16 | Int(flags)
            if let event = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                              modifierFlags: NSEvent.ModifierFlags(rawValue: flags),
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                              context: nil, subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
                                              data1: value, data2: -1)?.cgEvent {
                post(event)
            }
        }
    }
}
