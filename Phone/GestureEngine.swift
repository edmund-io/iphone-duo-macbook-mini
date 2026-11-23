import CoreGraphics
import Foundation

/// A committed gesture owns its contacts until the last lift.
struct GestureEngine {
    static let holdDuration: TimeInterval = 0.46
    private static let motionThreshold: CGFloat = 2
    private static let tapAllowance: CGFloat = 6
    private enum Phase {
        case idle, oneFinger, moving, dragging, twoFingers, threeFingers, rightTapEnding
        case scrolling, ignored
    }

    private var phase = Phase.idle
    private var contacts: [Int: CGPoint] = [:]
    private var origins: [Int: CGPoint] = [:]
    private var contactOrder: [Int] = []
    private var previousCenter = CGPoint.zero
    private var scrollStarted = false
    private var rightTapEligible = false
    private var started: TimeInterval = 0
    private var lastTap: (time: TimeInterval, point: CGPoint)?

    var isWaitingForHold: Bool { phase == .oneFinger }
    var hasContacts: Bool { !contacts.isEmpty }

    mutating func begin(_ new: [Int: CGPoint], at time: TimeInterval) -> [InputAction] {
        // Each begin event is newer than the existing fingers. IDs break ties
        // deterministically when UIKit delivers multiple new contacts together.
        let added = new.keys.filter { contacts[$0] == nil }.sorted()
        guard !added.isEmpty else { return [] }
        if contacts.isEmpty { started = time }
        for id in added { contacts[id] = new[id] }
        contactOrder.append(contentsOf: added)
        if contacts.count > 1 { lastTap = nil }
        if phase == .dragging { return [] }

        switch phase {
        case .idle, .oneFinger, .moving, .twoFingers:
            rightTapEligible = contacts.count == 2 && phase != .moving
            switch contacts.count {
            case 1: phase = .oneFinger
            case 2: phase = phase == .moving ? .scrolling : .twoFingers
            case 3 where phase != .moving: phase = .threeFingers
            default: phase = .ignored
            }
            origins = contacts
            previousCenter = center
        default:
            // Once a scroll or ignored chord owns the touches, wait for the last lift.
            phase = .ignored
            return finishScroll(.cancelled)
        }
        return []
    }

    mutating func move(_ updates: [Int: CGPoint], ending: Bool = false) -> [InputAction] {
        let steering = contactOrder.last
        let oldSteeringPoint = steering.flatMap { contacts[$0] }
        for (id, point) in updates where contacts[id] != nil { contacts[id] = point }
        guard !contacts.isEmpty else { return [] }

        if phase == .dragging {
            guard let id = steering, let previous = oldSteeringPoint, let point = updates[id] else { return [] }
            return pointerMove(from: previous, to: point)
        }

        let current = center
        switch phase {
        case .oneFinger:
            // Under the tap allowance, confirm a second sample moving in the
            // same direction. A single shift as a finger settles can still tap.
            let travel = Self.distance(current, previousCenter)
            let previous = oldSteeringPoint ?? previousCenter
            let progression = (previous.x - previousCenter.x) * (current.x - previous.x)
                            + (previous.y - previousCenter.y) * (current.y - previous.y)
            if travel > Self.tapAllowance || (!ending && travel > Self.motionThreshold && progression > 0) {
                phase = .moving
                lastTap = nil
            }
        case .twoFingers:
            let threshold = ending ? Self.tapAllowance : Self.motionThreshold
            if exceedsTapAllowance { rightTapEligible = false }
            let travel = Self.distance(current, previousCenter)
            if travel > threshold {
                // A fingertip settling before the third one lands can move the
                // midpoint. For small displacements, wait for both to move.
                let dx = current.x - previousCenter.x, dy = current.y - previousCenter.y
                let together = contacts.allSatisfy { id, point in
                    guard let start = origins[id] else { return false }
                    return (point.x - start.x) * dx + (point.y - start.y) * dy > 0
                }
                if travel > Self.tapAllowance || together { phase = .scrolling }
            }
        case .threeFingers:
            guard let action = ThreeFingerSwipe.action(from: origins, to: contacts) else { return [] }
            phase = .ignored
            return [action]
        case .rightTapEnding where exceedsTapAllowance:
            phase = .ignored
        default:
            break
        }

        switch phase {
        case .moving:
            defer { previousCenter = current }
            return pointerMove(from: previousCenter, to: current)
        case .scrolling:
            let dx = current.x - previousCenter.x
            let dy = current.y - previousCenter.y
            previousCenter = current
            guard dx != 0 || dy != 0 else { return [] }
            let scrollPhase: ScrollPhase = scrollStarted ? .changed : .began
            scrollStarted = true
            return [.scroll(dx: dx, dy: dy, phase: scrollPhase)]
        default:
            return []
        }
    }

    mutating func hold(at time: TimeInterval) -> [InputAction] {
        guard phase == .oneFinger, time >= started + Self.holdDuration else { return [] }
        phase = .dragging
        lastTap = nil
        return [.dragBegin]
    }

    mutating func end(_ ended: [Int: CGPoint], at time: TimeInterval, lastSample: [Int: CGPoint]? = nil) -> [InputAction] {
        guard ended.keys.contains(where: { contacts[$0] != nil }) else { return [] }
        var actions = move(lastSample ?? ended, ending: true)
        actions += finishScroll(.ended)
        let point = center
        for id in ended.keys { contacts.removeValue(forKey: id) }
        contactOrder.removeAll { ended[$0] != nil }
        if !contacts.isEmpty {
            // In a drag, the newest surviving contact already has its own
            // up-to-date position. A handoff produces zero pointer movement.
            if phase != .dragging {
                phase = phase == .twoFingers && rightTapEligible ? .rightTapEnding : .ignored
            }
            return actions
        }

        switch phase {
        case .oneFinger where time - started < Self.holdDuration:
            let double = lastTap.map { time - $0.time <= 0.34 && Self.distance(point, $0.point) <= 24 } ?? false
            actions.append(.click(count: double ? 2 : 1))
            lastTap = double ? nil : (time, point)
        case .twoFingers, .rightTapEnding:
            if rightTapEligible && time - started <= 0.34 { actions.append(.rightClick) }
        case .dragging:
            actions.append(.dragEnd)
        default:
            break
        }
        phase = .idle
        origins.removeAll()
        return actions
    }

    mutating func cancel() -> [InputAction] {
        let active = !contacts.isEmpty
        let scrollEnd = finishScroll(.cancelled)
        self = GestureEngine()
        return active ? scrollEnd + [.releaseAll] : []
    }

    private mutating func finishScroll(_ phase: ScrollPhase) -> [InputAction] {
        guard scrollStarted else { return [] }
        scrollStarted = false
        return [.scroll(dx: 0, dy: 0, phase: phase)]
    }

    private var exceedsTapAllowance: Bool {
        contacts.contains { id, point in
            origins[id].map { Self.distance(point, $0) > Self.tapAllowance } ?? false
        }
    }

    private var center: CGPoint {
        guard !contacts.isEmpty else { return .zero }
        let sum = contacts.values.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: sum.x / CGFloat(contacts.count), y: sum.y / CGFloat(contacts.count))
    }

    private func pointerMove(from previous: CGPoint, to point: CGPoint) -> [InputAction] {
        guard point != previous else { return [] }
        return [.move(dx: point.x - previous.x, dy: point.y - previous.y)]
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
