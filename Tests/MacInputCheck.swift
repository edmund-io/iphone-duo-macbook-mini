import AppKit
import CoreGraphics
import Carbon.HIToolbox
import Foundation

/// Exercise Quartz events in memory without changing the Mac desktop.
@main
struct MacInputCheck {
    @MainActor static func main() {
        var events: [CGEvent] = []
        let input = MacInput(cursor: { CGPoint(x: 10, y: 12) },
                             bounds: { CGRect(x: 0, y: 0, width: 200, height: 100) },
                             brightness: nil, post: { events.append($0) })
        input.handle(.move(dx: 3.5, dy: -.infinity))
        precondition(events.isEmpty)
        input.handle(.move(dx: 0.5, dy: -0.5))
        input.handle(.move(dx: 0.5, dy: -0.5))
        input.handle(.dragBegin)
        input.handle(.move(dx: 500, dy: 500))
        input.releaseAll()
        precondition(events.map(\.type) == [.mouseMoved, .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp])
        precondition(events[1].location == CGPoint(x: 11, y: 11))
        precondition(events.last?.location == CGPoint(x: 199, y: 99))
        events = []
        input.handle(.click(count: 2))
        input.handle(.rightClick)
        precondition(events.map(\.type) == [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp])
        precondition(events[0].getIntegerValueField(.mouseEventClickState) == 2)
        events = []
        input.handle(.scroll(dx: 0, dy: 0, phase: .began))
        input.handle(.scroll(dx: -0.4, dy: 0.4, phase: .changed))
        input.handle(.scroll(dx: -0.7, dy: 1.7, phase: .changed))
        input.releaseAll()
        precondition(events.map(\.type) == [.scrollWheel, .scrollWheel, .scrollWheel])
        precondition(events[1].getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 2)
        precondition(events[1].getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == -1)
        precondition(events[2].getIntegerValueField(.scrollWheelEventScrollPhase) == Int64(CGScrollPhase.cancelled.rawValue))
        events = []
        input.handle(.key(code: UInt16(kVK_ANSI_C), modifiers: [.command, .shift]))
        precondition(events.map(\.type) == [.flagsChanged, .flagsChanged, .keyDown, .keyUp, .flagsChanged, .flagsChanged])
        precondition(events[2].flags.contains([.maskCommand, .maskShift]))
        precondition(events.last?.flags == [])
        events = []
        let navigationKeys: [(MacNavigation, Int)] = [
            (.spaceLeft, kVK_LeftArrow), (.spaceRight, kVK_RightArrow),
            (.missionControl, kVK_UpArrow), (.appWindows, kVK_DownArrow)
        ]
        for (action, arrow) in navigationKeys {
            input.handle(.navigation(action))
            precondition(events.map(\.type) == [.flagsChanged, .keyDown, .keyUp, .flagsChanged])
            precondition(events[1].getIntegerValueField(.keyboardEventKeycode) == Int64(arrow))
            precondition(events[2].getIntegerValueField(.keyboardEventKeycode) == Int64(arrow))
            precondition(events[1].flags == [.maskControl, .maskNumericPad, .maskSecondaryFn])
            precondition(events.last?.flags == [])
            events.removeAll()
        }
        input.handle(.dragBegin)
        input.handle(.navigation(.spaceRight))
        precondition(events.prefix(3).map(\.type) == [.leftMouseDown, .leftMouseUp, .flagsChanged])
        events.removeAll()
        input.handle(.scroll(dx: 0, dy: 0, phase: .began))
        input.handle(.navigation(.missionControl))
        precondition(events[1].getIntegerValueField(.scrollWheelEventScrollPhase) == Int64(CGScrollPhase.cancelled.rawValue))
        precondition(events[2].type == .flagsChanged)
        events.removeAll()
        let otherDisplay = MacInput(cursor: { CGPoint(x: -300, y: 20) },
                                    bounds: { CGRect(x: 0, y: 0, width: 200, height: 100) },
                                    post: { events.append($0) })
        otherDisplay.handle(.navigation(.spaceLeft))
        precondition(events.first?.type == .mouseMoved && events.first?.location == CGPoint(x: 100, y: 50))
        events.removeAll()
        input.handle(.text("é👩🏿‍💻文\n"))
        precondition(events.count == 8)
        var result = ""
        for event in events.prefix(6) where event.type == .keyDown {
            var count = 0
            var units = [UniChar](repeating: 0, count: 64)
            event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &count, unicodeString: &units)
            result += String(decoding: units.prefix(count), as: UTF16.self)
        }
        precondition(result == "é👩🏿‍💻文")
        precondition(events.last?.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Return))
        events = []
        let mediaKeys: [MediaKey] = [.brightnessDown, .brightnessUp, .previous, .playPause,
                                    .next, .mute, .volumeDown, .volumeUp]
        for key in mediaKeys { input.handle(.media(key)) }
        precondition(events.count == 16)
        let codes = events.compactMap { NSEvent(cgEvent: $0)?.data1 }
        precondition(codes[0] == 0x30a00 && codes[1] == 0x30b00 && codes[2] == 0x20a00)
        var level: Float = 0.5
        var writes: [Float] = []
        let adjustable = DisplayBrightness(read: { _ in level }, write: { _, value in
            level = value
            writes.append(value)
            return true
        })
        events.removeAll()
        let direct = MacInput(brightness: adjustable, post: { events.append($0) })
        direct.handle(.media(.brightnessDown))
        direct.handle(.media(.brightnessUp))
        precondition(writes == [0.4375, 0.5] && events.isEmpty)
        level = 0.99
        direct.handle(.media(.brightnessUp))
        direct.handle(.media(.brightnessUp))
        precondition(level == 1 && writes.count == 3)
        level = .nan
        direct.handle(.media(.brightnessDown))
        precondition(events.count == 2 && writes.count == 3)
        let failed = DisplayBrightness(read: { _ in 0.5 }, write: { _, _ in false })
        MacInput(brightness: failed, post: { events.append($0) }).handle(.media(.brightnessUp))
        precondition(events.count == 4)
        checkDesktopCoordinates()
        print("Verified cursor, drag, clicks, scroll, shortcut chords, Spaces and window navigation, Unicode, brightness and media using captured events.")
    }

    @MainActor private static func checkDesktopCoordinates() {
        var events: [CGEvent] = []
        let input = MacInput(cursor: { CGPoint(x: 30, y: 20) },
                             bounds: { CGRect(x: -1600, y: -90, width: 1600, height: 900) },
                             brightness: nil, post: { events.append($0) })
        let first = DesktopPoint(x: 0, y: 0), last = DesktopPoint(x: 1, y: 1)
        input.handle(.desktop(.click(count: 1), at: DesktopPoint(x: .nan, y: 0)))
        input.handle(.desktop(.rightClick, at: DesktopPoint(x: 1.01, y: 0)))
        precondition(events.isEmpty)
        input.handle(.desktop(.click(count: 2), at: first))
        precondition(events.suffix(2).map(\.type) == [.leftMouseDown, .leftMouseUp])
        precondition(events.last?.location == CGPoint(x: -1600, y: -90))
        precondition(events.last?.getIntegerValueField(.mouseEventClickState) == 2)
        events.removeAll()
        input.handle(.desktop(.dragBegin, at: first))
        input.handle(.desktop(.dragMove, at: last))
        input.releaseAll()
        precondition(events.map(\.type) == [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
        precondition(events.last?.location == CGPoint(x: -1, y: 809))
        events.removeAll()
        input.handle(.desktop(.scroll(dx: 0, dy: 3, phase: .began), at: first))
        input.handle(.desktop(.scroll(dx: 0, dy: 2, phase: .changed), at: last))
        input.handle(.desktop(.scroll(dx: 0, dy: 0, phase: .ended), at: last))
        let wheels = events.filter { $0.type == .scrollWheel }
        precondition(wheels.count == 4 && wheels.allSatisfy { $0.location == CGPoint(x: -1600, y: -90) })
    }
}
