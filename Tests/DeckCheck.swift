import Foundation

@main
enum DeckCheck {
    static func main() {
        var pad = GestureEngine()
        let first = [1: CGPoint(x: 25, y: 30)]
        let second = [2: CGPoint(x: 100, y: 30)]
        let both = first.merging(second) { a, _ in a }

        // Dispatch the first click immediately. The next click carries the double-click count.
        precondition(pad.begin(first, at: 0).isEmpty)
        precondition(pad.end(first, at: 0.05) == [.click(count: 1)])
        precondition(pad.begin(first, at: 0.15).isEmpty)
        precondition(pad.end(first, at: 0.20) == [.click(count: 2)])

        precondition(pad.begin(both, at: 1).isEmpty)
        precondition(pad.end(first, at: 1.1).isEmpty)
        precondition(pad.end(second, at: 1.12) == [.rightClick])
        precondition(pad.begin(both, at: 2).isEmpty)
        let moved = both.mapValues { CGPoint(x: $0.x, y: $0.y + 12) }
        precondition(pad.move(moved) == [.scroll(dx: 0, dy: 12, phase: .began)])
        precondition(pad.cancel() == [.scroll(dx: 0, dy: 0, phase: .cancelled), .releaseAll])
        precondition(pad.end(moved, at: 2.2).isEmpty)

        precondition(pad.begin(first, at: 3).isEmpty)
        precondition(pad.hold(at: 3.5) == [.dragBegin])
        let drag = [1: CGPoint(x: 38, y: 33)]
        precondition(pad.move(drag) == [.move(dx: 13, dy: 3)])
        precondition(pad.end(drag, at: 4) == [.dragEnd])
        precondition(pad.cancel().isEmpty)
        precondition(pad.begin(first, at: 5).isEmpty)
        precondition(pad.hold(at: 5.5) == [.dragBegin])
        precondition(pad.cancel() == [.releaseAll])
        checkThreeFingerSwipes()

        let physicalKeys = DeckKey.physicalRows.flatMap { $0 }
        func keyCode(_ label: String) -> UInt16? {
            guard let key = physicalKeys.first(where: { $0.label == label }), case .key(let code) = key.action else { return nil }
            return code
        }
        precondition(keyCode("C") == 8 && keyCode("V") == 9 && keyCode("Z") == 6)
        precondition(keyCode("return") == 36 && keyCode("delete") == 51)
        precondition(DeckKey.action(for: "1", modifiers: .command) == .key(code: 18, modifiers: .command))
        precondition(DeckKey.action(for: "?", modifiers: .command) == .key(code: 44, modifiers: [.command, .shift]))
        precondition(DeckKey.action(for: "€", modifiers: []) == .text("€"))
        precondition(DeckKey.functionRow(media: false).count == 14)
        let functionKeys = DeckKey.functionRow(media: true)
        precondition(functionKeys.contains { if case .media(.playPause) = $0.action { return true }; return false })
        guard case .settings = functionKeys.last?.action else { preconditionFailure("Missing settings cap") }
        precondition(functionKeys.map { $0.timing([]) }.allSatisfy { $0 == .up })
        precondition(functionKeys.compactMap(\.functionLegend) == (1...12).map { "F" + String($0) })

        let letters = DeckKey.rows.joined()
        precondition(letters.allSatisfy { $0.timing([]) == .down && $0.timing(.shift) == .down })
        precondition(physicalKeys.first { $0.label == "space" || $0.spoken == "Space" }?.timing([]) == .down)
        for modifier in [KeyModifiers.command, .control, .option, [.command, .shift]] {
            precondition(letters.allSatisfy { $0.timing(modifier) == .up })
            precondition(DeckKey.printableTiming(modifier) == .up)
        }
        for control in [DeckKey.deleteKey, .returnKey, .commandKey, .capsKey, .fnKey] {
            precondition(control.timing([]) == .up)
        }
        var touch = KeyPress()
        precondition(touch.begin(.down))
        precondition(!touch.begin(.up)) // Layout/selected modifiers can change mid-touch.
        touch.move(inside: true)
        precondition(!touch.end(inside: true))
        precondition(!touch.end(inside: true))
        precondition(!touch.begin(.up))
        precondition(touch.end(inside: true))
        precondition(!touch.begin(.up))
        touch.move(inside: false)
        touch.move(inside: true)
        precondition(!touch.isHighlighted && !touch.end(inside: true))
        precondition(!touch.begin(.up))
        touch.cancel()
        precondition(!touch.end(inside: true))
        precondition(!touch.begin(.up))
        precondition(!touch.end(inside: false))
        print("Trackpad gestures, three-finger navigation, key timing, slide-off cancellation, and ANSI deck mappings passed.")
    }

    private static func checkThreeFingerSwipes() {
        let starts = [1: CGPoint(x: 30, y: 45), 2: CGPoint(x: 49, y: 41), 3: CGPoint(x: 68, y: 47)]
        let firstTwo = starts.filter { $0.key != 3 }
        let third = starts.filter { $0.key == 3 }
        func moved(_ dx: CGFloat, _ dy: CGFloat) -> [Int: CGPoint] {
            starts.mapValues { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        }

        // Staggered landings and lifts own one action until the last finger is up.
        let swipes: [(CGFloat, CGFloat, MacNavigation)] = [
            (35, 2, .spaceLeft), (-40, -4, .spaceRight), (4, -30, .missionControl), (0, 32, .appWindows)
        ]
        for (dx, dy, action) in swipes {
            var pad = GestureEngine()
            precondition(pad.begin(firstTwo, at: 0).isEmpty)
            precondition(pad.begin(third, at: 0.03).isEmpty)
            precondition(!pad.isWaitingForHold && pad.hold(at: 0.5).isEmpty)
            let points = moved(dx, dy)
            precondition(pad.move(points.filter { $0.key != 3 }).isEmpty)
            precondition(pad.move(points.filter { $0.key == 3 }) == [.navigation(action)])
            precondition(pad.move(moved(dx * 2, dy * 2)).isEmpty)
            precondition(pad.end(points.filter { $0.key == 1 }, at: 0.22).isEmpty)
            precondition(pad.move(points).isEmpty)
            precondition(pad.end(points.filter { $0.key != 1 }, at: 0.24).isEmpty)
        }

        var pad = GestureEngine()
        precondition(pad.begin(firstTwo, at: 0).isEmpty)
        let settled = [1: CGPoint(x: 35, y: 45)]
        precondition(pad.move(settled).isEmpty) // One fingertip settles as the third lands.
        precondition(pad.begin(third, at: 0.04).isEmpty)
        precondition(pad.end(moved(36, 0), at: 0.2) == [.navigation(.spaceLeft)])
        for rejected in [starts, moved(10, 1), moved(32, 30)] {
            precondition(pad.begin(starts, at: 1).isEmpty)
            precondition(pad.end(rejected, at: 1.15).isEmpty)
        }
        precondition(pad.begin(starts, at: 2).isEmpty)
        precondition(pad.move(moved(42, 0).filter { $0.key != 3 }).isEmpty) // Stationary third finger.
        precondition(pad.end(third, at: 2.2).isEmpty)
        precondition(pad.move(moved(70, 0)).isEmpty)
        precondition(pad.end(firstTwo, at: 2.3).isEmpty)
        precondition(pad.begin(starts, at: 3).isEmpty)
        let fourth = [4: CGPoint(x: 81, y: 51)]
        precondition(pad.begin(fourth, at: 3.05).isEmpty)
        precondition(pad.end(fourth, at: 3.08).isEmpty)
        precondition(pad.end(moved(35, 0), at: 3.2).isEmpty)

        // A third finger cannot turn a committed scroll into a workspace switch.
        precondition(pad.begin(firstTwo, at: 4).isEmpty)
        precondition(pad.move(moved(12, 0).filter { $0.key != 3 }) == [.scroll(dx: 12, dy: 0, phase: .began)])
        precondition(pad.begin(third, at: 4.1) == [.scroll(dx: 0, dy: 0, phase: .cancelled)])
        precondition(pad.end(moved(60, 0), at: 4.3).isEmpty)
        precondition(pad.begin(starts, at: 5).isEmpty)
        precondition(pad.cancel() == [.releaseAll])
        precondition(pad.end(moved(40, 0), at: 5.2).isEmpty)
        precondition(pad.begin(starts, at: 6).isEmpty)
        let finalSample = moved(-30, 0)
        precondition(pad.end(finalSample.filter { $0.key == 2 }, at: 6.2, lastSample: finalSample) == [.navigation(.spaceRight)])
        precondition(pad.end(finalSample.filter { $0.key != 2 }, at: 6.3).isEmpty)
    }
}
