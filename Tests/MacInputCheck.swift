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
                             post: { events.append($0) })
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
        print("Verified cursor, drag, clicks, scroll, shortcut chords, Unicode, brightness and media using captured events.")
    }
}
