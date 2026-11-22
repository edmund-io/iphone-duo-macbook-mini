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

        var touch = DesktopGestures()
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
        precondition(touch.move(right, viewport: &viewport) == [.desktop(.dragBegin, at: center),
                                                                .desktop(.dragMove, at: DesktopPoint(x: 0.75, y: 0.5))])
        precondition(touch.cancel() == [.releaseAll])
        precondition(touch.end(right, at: 2.4, viewport: &viewport).isEmpty)

        let pair = [1: CGPoint(x: 80, y: 100), 2: CGPoint(x: 120, y: 100)]
        _ = touch.begin(pair, at: 3, viewport: viewport)
        precondition(touch.end([2: pair[2]!], at: 3.08, viewport: &viewport).isEmpty)
        precondition(touch.end([1: pair[1]!], at: 3.12, viewport: &viewport) == [.desktop(.rightClick, at: center)])

        _ = touch.begin(pair, at: 4, viewport: viewport)
        let scroll = pair.mapValues { CGPoint(x: $0.x, y: $0.y + 12) }
        precondition(touch.move(scroll, viewport: &viewport) == [.desktop(.scroll(dx: 0, dy: 12, phase: .began), at: center)])
        precondition(touch.end(scroll, at: 4.3, viewport: &viewport) == [.desktop(.scroll(dx: 0, dy: 0, phase: .ended), at: center)])
        precondition(viewport.frame == fitFrame)

        _ = touch.begin(pair, at: 5, viewport: viewport)
        let spread = [1: CGPoint(x: 60, y: 100), 2: CGPoint(x: 140, y: 100)]
        precondition(touch.move(spread, viewport: &viewport).isEmpty && viewport.zoom == 2)
        let panned = spread.mapValues { CGPoint(x: $0.x + 25, y: $0.y) }
        precondition(touch.move(panned, viewport: &viewport).isEmpty && viewport.zoom == 2)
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
        try checkWelcomeCompatibility()
        print("Verified aspect fit, zoom, direct desktop gestures, cancellation and legacy welcome compatibility.")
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
