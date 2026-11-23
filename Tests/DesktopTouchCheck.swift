import CoreGraphics
import Foundation

@main struct DesktopTouchCheck {
    static func main() throws {
        var viewport = DesktopViewport(bounds: CGRect(x: 0, y: 0, width: 200, height: 200),
                                       videoSize: CGSize(width: 1920, height: 1080))
        let fitFrame = CGRect(x: 0, y: 43.75, width: 200, height: 112.5)
        precondition(viewport.frame == fitFrame)
        precondition(viewport.point(at: CGPoint(x: 30, y: 40)) == nil)
        precondition(viewport.point(at: CGPoint(x: 200, y: 156.25)) == DesktopPoint(x: 1, y: 1))

        var touch = DesktopGestures(mode: .pointer)
        let middle = CGPoint(x: 100, y: 100), center = DesktopPoint(x: 0.5, y: 0.5)
        let m = [1: middle]
        _ = touch.begin([1: CGPoint(x: 100, y: 20)], at: 0, viewport: viewport)
        precondition(touch.end(m, at: 0.1, viewport: &viewport).isEmpty)
        _ = touch.begin(m, at: 1, viewport: viewport)
        precondition(touch.end(m, at: 1.1, viewport: &viewport) == [.desktop(.click(count: 1), at: center)])
        _ = touch.begin(m, at: 1.2, viewport: viewport)
        precondition(touch.end(m, at: 1.28, viewport: &viewport) == [.desktop(.click(count: 2), at: center)])
        _ = touch.begin(m, at: 2, viewport: viewport)
        let right = [1: CGPoint(x: 150, y: 100)]
        precondition(touch.move(right, at: 2.04, viewport: &viewport) == [.desktop(.dragBegin, at: center),
                                                                         .desktop(.dragMove, at: DesktopPoint(x: 0.75, y: 0.5))])
        precondition(touch.cancel() == [.releaseAll])
        precondition(touch.end(right, at: 2.4, viewport: &viewport).isEmpty)

        let pair = [1: CGPoint(x: 80, y: 100), 2: CGPoint(x: 120, y: 100)]
        _ = touch.begin(pair, at: 3, viewport: viewport)
        precondition(touch.end([2: pair[2]!], at: 3.08, viewport: &viewport).isEmpty)
        precondition(touch.end([1: pair[1]!], at: 3.12, viewport: &viewport) == [.desktop(.rightClick, at: center)])

        _ = touch.begin(pair, at: 4, viewport: viewport)
        let scroll = pair.mapValues { CGPoint(x: $0.x, y: $0.y + 12) }
        precondition(touch.move(scroll, at: 4.1, viewport: &viewport) == [.desktop(.scroll(dx: 0, dy: 12, phase: .began), at: center)])
        precondition(touch.end(scroll, at: 4.3, viewport: &viewport) == [.desktop(.scroll(dx: 0, dy: 0, phase: .ended), at: center)])
        precondition(viewport.frame == fitFrame)

        _ = touch.begin(pair, at: 5, viewport: viewport)
        let spread = [1: CGPoint(x: 60, y: 100), 2: CGPoint(x: 140, y: 100)]
        precondition(touch.move(spread, at: 5.1, viewport: &viewport).isEmpty && viewport.zoom == 2)
        let panned = spread.mapValues { CGPoint(x: $0.x + 25, y: $0.y) }
        precondition(touch.move(panned, at: 5.2, viewport: &viewport).isEmpty && viewport.zoom == 2)
        precondition(viewport.point(at: CGPoint(x: 125, y: 100)) == center)
        precondition(touch.end(panned, at: 5.7, viewport: &viewport).isEmpty)
        let tap = [1: CGPoint(x: 125, y: 100)]
        _ = touch.begin(tap, at: 6, viewport: viewport)
        precondition(touch.end(tap, at: 6.2, viewport: &viewport) == [.desktop(.click(count: 1), at: center)])
        _ = touch.begin(tap, at: 8, viewport: viewport)
        let edge = [1: CGPoint(x: 270, y: 100)]
        let visibleRight = viewport.point(at: CGPoint(x: 200, y: 100))!
        precondition(touch.end(edge, at: 8.4, viewport: &viewport) == [
            .desktop(.dragBegin, at: center), .desktop(.dragMove, at: visibleRight), .desktop(.dragEnd, at: visibleRight)
        ])
        viewport.fit()
        precondition(viewport.frame == fitFrame)
        checkTabletTouch()
        checkTwoFingerModes()
        checkThreeFingerGestures()
        try checkWelcomeCompatibility()
        print("Verified Tablet and Pointer gestures, three-finger navigation, pan and zoom, cancellation and legacy welcome compatibility.")
    }

    private static func checkTabletTouch() {
        var viewport = DesktopViewport(bounds: CGRect(x: 0, y: 0, width: 200, height: 200),
                                       videoSize: CGSize(width: 200, height: 200))
        var touch = DesktopGestures()
        let start = [1: CGPoint(x: 80, y: 100)], origin = DesktopPoint(x: 0.4, y: 0.5)
        let near = [1: CGPoint(x: 83, y: 102)]
        let moved = [1: CGPoint(x: 84, y: 114)], destination = DesktopPoint(x: 0.42, y: 0.57)
        let farther = [1: CGPoint(x: 82, y: 122)]

        _ = touch.begin(start, at: 0, viewport: viewport)
        precondition(touch.end(start, at: 0.1, viewport: &viewport) == [.desktop(.click(count: 1), at: origin)])
        _ = touch.begin(start, at: 0.2, viewport: viewport)
        precondition(touch.end(start, at: 0.25, viewport: &viewport) == [.desktop(.click(count: 2), at: origin)])

        _ = touch.begin(start, at: 1, viewport: viewport)
        precondition(touch.move(near, at: 1.1, viewport: &viewport).isEmpty)
        precondition(touch.move(moved, at: 1.2, viewport: &viewport) ==
                     [.desktop(.scroll(dx: 4, dy: 14, phase: .began), at: origin)])
        // The finger crossed the motion threshold before the hold time. It stays a scroll until lift.
        precondition(touch.move(farther, at: 1.8, viewport: &viewport) ==
                     [.desktop(.scroll(dx: -2, dy: 8, phase: .changed), at: origin)])
        precondition(touch.end(farther, at: 1.9, viewport: &viewport) ==
                     [.desktop(.scroll(dx: 0, dy: 0, phase: .ended), at: origin)])

        _ = touch.begin(start, at: 2, viewport: viewport)
        precondition(touch.move(near, at: 2.5, viewport: &viewport).isEmpty)
        precondition(touch.move(moved, at: 2.6, viewport: &viewport) ==
                     [.desktop(.dragBegin, at: origin), .desktop(.dragMove, at: destination)])
        precondition(touch.end(moved, at: 2.7, viewport: &viewport) == [.desktop(.dragEnd, at: destination)])
        _ = touch.begin(start, at: 3, viewport: viewport)
        precondition(touch.end(start, at: 3.6, viewport: &viewport).isEmpty)

        _ = touch.begin(start, at: 4, viewport: viewport)
        _ = touch.move(moved, at: 4.1, viewport: &viewport)
        precondition(touch.setMode(.pointer) == [.desktop(.scroll(dx: 0, dy: 0, phase: .cancelled), at: origin)])
        precondition(touch.move(farther, at: 4.5, viewport: &viewport).isEmpty)
        precondition(touch.end(farther, at: 4.6, viewport: &viewport).isEmpty)
        _ = touch.begin(start, at: 5, viewport: viewport)
        precondition(touch.move(moved, at: 5.05, viewport: &viewport) ==
                     [.desktop(.dragBegin, at: origin), .desktop(.dragMove, at: destination)])
        precondition(touch.setMode(.tablet) == [.releaseAll])
        precondition(touch.end(moved, at: 5.2, viewport: &viewport).isEmpty)

        _ = touch.begin(start, at: 6, viewport: viewport)
        _ = touch.move(moved, at: 6.1, viewport: &viewport)
        let second = [2: CGPoint(x: 126, y: 114)]
        precondition(touch.begin(second, at: 6.2, viewport: viewport) ==
                     [.desktop(.scroll(dx: 0, dy: 0, phase: .cancelled), at: origin)])
        precondition(touch.end(second, at: 6.25, viewport: &viewport).isEmpty)
        precondition(touch.end(moved, at: 6.3, viewport: &viewport).isEmpty)
    }

    private static func checkTwoFingerModes() {
        let pair = [1: CGPoint(x: 80, y: 100), 2: CGPoint(x: 120, y: 100)]
        let shifted = pair.mapValues { CGPoint(x: $0.x + 20, y: $0.y) }
        let spread = [1: CGPoint(x: 60, y: 100), 2: CGPoint(x: 140, y: 100)]
        let center = DesktopPoint(x: 0.5, y: 0.5)
        for mode in DesktopTouchMode.allCases {
            var touch = DesktopGestures(mode: mode)
            var viewport = DesktopViewport(bounds: CGRect(x: 0, y: 0, width: 200, height: 200),
                                           videoSize: CGSize(width: 200, height: 200))
            _ = touch.begin(pair, at: 0, viewport: viewport)
            precondition(touch.end(pair, at: 0.1, viewport: &viewport) == [.desktop(.rightClick, at: center)])
            _ = touch.begin(pair, at: 1, viewport: viewport)
            precondition(touch.move(shifted, at: 1.1, viewport: &viewport) ==
                         [.desktop(.scroll(dx: 20, dy: 0, phase: .began), at: center)])
            precondition(touch.cancel() == [.desktop(.scroll(dx: 0, dy: 0, phase: .cancelled), at: center)])
            _ = touch.begin(pair, at: 2, viewport: viewport)
            precondition(touch.move(spread, at: 2.1, viewport: &viewport).isEmpty)
            precondition(touch.end(spread, at: 2.2, viewport: &viewport).isEmpty && viewport.zoom == 2)
            _ = touch.begin(pair, at: 3, viewport: viewport)
            let actions = touch.move(shifted, at: 3.1, viewport: &viewport)
            if mode == .tablet {
                precondition(actions.isEmpty && viewport.point(at: CGPoint(x: 120, y: 100)) == center)
                precondition(touch.cancel().isEmpty)
            } else {
                precondition(actions == [.desktop(.scroll(dx: 20, dy: 0, phase: .began), at: center)])
                precondition(viewport.point(at: CGPoint(x: 100, y: 100)) == center)
            }
        }
    }

    private static func checkThreeFingerGestures() {
        let group = [1: CGPoint(x: 60, y: 95), 2: CGPoint(x: 100, y: 100), 3: CGPoint(x: 140, y: 105)]
        let pair = group.filter { $0.key != 3 }
        let third = [3: group[3]!]
        let right = group.mapValues { CGPoint(x: $0.x + 40, y: $0.y) }
        let up = group.mapValues { CGPoint(x: $0.x, y: $0.y - 40) }
        for mode in DesktopTouchMode.allCases {
            var viewport = DesktopViewport(bounds: CGRect(x: 0, y: 0, width: 200, height: 200),
                                           videoSize: CGSize(width: 1920, height: 1080))
            var touch = DesktopGestures(mode: mode)

            // All fingers must begin inside the video, including the first of a staggered chord.
            let margin = [1: CGPoint(x: 60, y: 20)]
            _ = touch.begin(margin, at: 0, viewport: viewport)
            _ = touch.move([1: group[1]!], at: 0.02, viewport: &viewport)
            _ = touch.begin(group.filter { $0.key != 1 }, at: 0.04, viewport: viewport)
            precondition(touch.end(right, at: 0.3, viewport: &viewport).isEmpty)

            viewport.pinch(from: group[2]!, to: group[2]!, scale: 2)
            let originalFrame = viewport.frame
            _ = touch.begin(pair, at: 1, viewport: viewport)
            _ = touch.begin(third, at: 1.03, viewport: viewport)
            precondition(touch.move(right, at: 1.2, viewport: &viewport) == [.navigation(.spaceLeft)])
            precondition(touch.move(up, at: 1.3, viewport: &viewport).isEmpty)
            precondition(touch.end(third, at: 1.4, viewport: &viewport).isEmpty)
            precondition(touch.end(pair, at: 1.5, viewport: &viewport).isEmpty && viewport.frame == originalFrame)

            _ = touch.begin(group, at: 2, viewport: viewport)
            // UIKit can deliver the first sample beyond the threshold on lift,
            // with new positions for both fingers that remain on the glass.
            let firstUp = [3: up[3]!]
            precondition(touch.end(firstUp, at: 2.2, viewport: &viewport, lastSample: up) == [.navigation(.missionControl)])
            precondition(touch.end(up.filter { $0.key != 3 }, at: 2.3, viewport: &viewport).isEmpty)
            _ = touch.begin(group, at: 3, viewport: viewport)
            _ = touch.begin([4: CGPoint(x: 170, y: 95)], at: 3.01, viewport: viewport)
            precondition(touch.end([4: CGPoint(x: 170, y: 95)], at: 3.1, viewport: &viewport).isEmpty)
            precondition(touch.end(right, at: 3.2, viewport: &viewport).isEmpty)

            // Adding a third finger during a committed scroll, pinch or drag must never switch Spaces.
            viewport.fit()
            _ = touch.begin(pair, at: 4, viewport: viewport)
            let scroll = pair.mapValues { CGPoint(x: $0.x, y: $0.y + 14) }
            let anchor = viewport.point(at: CGPoint(x: 80, y: 97.5))!
            precondition(touch.move(scroll, at: 4.1, viewport: &viewport) ==
                         [.desktop(.scroll(dx: 0, dy: 14, phase: .began), at: anchor)])
            precondition(touch.begin(third, at: 4.2, viewport: viewport) ==
                         [.desktop(.scroll(dx: 0, dy: 0, phase: .cancelled), at: anchor)])
            precondition(touch.end(right, at: 4.4, viewport: &viewport).isEmpty)
            _ = touch.begin(pair, at: 5, viewport: viewport)
            let spread = [1: CGPoint(x: 40, y: 95), 2: CGPoint(x: 120, y: 100)]
            precondition(touch.move(spread, at: 5.1, viewport: &viewport).isEmpty && viewport.zoom > 1)
            precondition(touch.begin(third, at: 5.2, viewport: viewport).isEmpty)
            precondition(touch.end(right, at: 5.3, viewport: &viewport).isEmpty)

            _ = touch.begin([1: group[1]!], at: 6, viewport: viewport)
            let drag = touch.move([1: right[1]!], at: 6.6, viewport: &viewport)
            precondition(drag.count == 2)
            precondition(touch.begin(group.filter { $0.key != 1 }, at: 6.7, viewport: viewport) == [.releaseAll])
            precondition(touch.end(up, at: 6.8, viewport: &viewport).isEmpty)

            _ = touch.begin(group, at: 7, viewport: viewport)
            precondition(touch.cancel().isEmpty)
            precondition(touch.end(right, at: 7.2, viewport: &viewport).isEmpty)
        }
    }

    private static func checkWelcomeCompatibility() throws {
        enum OldControl: Codable, Equatable { case welcome(mac: String) }
        let old = try JSONEncoder().encode(OldControl.welcome(mac: "Fixture"))
        let modern = try JSONEncoder().encode(ControlMessage.welcome(mac: "Fixture", directTouch: true))
        let oldOnNew = try JSONDecoder().decode(ControlMessage.self, from: old)
        let newOnOld = try JSONDecoder().decode(OldControl.self, from: modern)
        precondition(oldOnNew == .welcome(mac: "Fixture") && newOnOld == .welcome(mac: "Fixture"))
        let action = InputAction.desktop(.scroll(dx: 2, dy: 3, phase: .began), at: DesktopPoint(x: 0.4, y: 0.2))
        let encoded = try JSONEncoder().encode(ControlMessage.input(action))
        let decoded = try JSONDecoder().decode(ControlMessage.self, from: encoded)
        precondition(decoded == .input(action))
    }
}
