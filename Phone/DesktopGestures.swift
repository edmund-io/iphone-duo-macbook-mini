import CoreGraphics
import Foundation

/// All touch locations and display frames are in the video surface's local coordinates.
struct DesktopViewport {
    let bounds: CGRect
    let videoSize: CGSize
    private(set) var zoom: CGFloat = 1
    private var offset = CGPoint.zero

    var frame: CGRect {
        guard videoSize.width > 0, videoSize.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / videoSize.width, bounds.height / videoSize.height) * zoom
        let width = videoSize.width * scale, height = videoSize.height * scale
        return CGRect(x: bounds.midX - width / 2 + offset.x, y: bounds.midY - height / 2 + offset.y,
                      width: width, height: height)
    }

    init(bounds: CGRect, videoSize: CGSize) {
        self.bounds = bounds
        self.videoSize = videoSize
    }

    func point(at location: CGPoint, clamp: Bool = false) -> DesktopPoint? {
        let rect = frame
        guard rect.width > 0, rect.height > 0, location.x.isFinite, location.y.isFinite else { return nil }
        let visible = bounds.intersection(rect)
        guard !visible.isNull else { return nil }
        let position = CGPoint(x: min(visible.maxX, max(visible.minX, location.x)),
                               y: min(visible.maxY, max(visible.minY, location.y)))
        guard clamp || position == location else { return nil }
        let x = (position.x - rect.minX) / rect.width, y = (position.y - rect.minY) / rect.height
        return DesktopPoint(x: min(1, max(0, x)), y: min(1, max(0, y)))
    }

    mutating func pinch(from oldCenter: CGPoint, to newCenter: CGPoint, scale: CGFloat) {
        guard scale.isFinite, scale > 0,
              let anchor = point(at: oldCenter, clamp: true) else { return }
        zoom = min(4, max(1, zoom * scale))
        let size = frame.size
        func shift(_ target: CGFloat, anchor: Double, length: CGFloat, middle: CGFloat, viewport: CGFloat) -> CGFloat {
            let limit = max(0, (length - viewport) / 2)
            let proposed = target + (0.5 - anchor) * length - middle
            return min(limit, max(-limit, proposed))
        }
        offset = CGPoint(x: shift(newCenter.x, anchor: anchor.x, length: size.width, middle: bounds.midX, viewport: bounds.width),
                         y: shift(newCenter.y, anchor: anchor.y, length: size.height, middle: bounds.midY, viewport: bounds.height))
    }

    mutating func fit() { zoom = 1; offset = .zero }
}

struct DesktopGestures {
    private enum Phase { case idle, one, drag, two, scroll, pinch, finishingRightTap, ignored }
    private var phase = Phase.idle
    private var contacts: [Int: CGPoint] = [:]
    private var starts: [Int: CGPoint] = [:]
    private var firstPoint: DesktopPoint?
    private var anchor: DesktopPoint?
    private var initialSpan: CGFloat = 0
    private var previousSpan: CGFloat = 0
    private var initialCenter = CGPoint.zero
    private var previousCenter = CGPoint.zero
    private var beganAt: TimeInterval = 0
    private var previousTap: (CGPoint, TimeInterval)?
    private var rightTapPossible = false
    private static let tapSlop: CGFloat = 6

    private var center: CGPoint {
        let total = contacts.values.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: total.x / CGFloat(contacts.count), y: total.y / CGFloat(contacts.count))
    }

    private var span: CGFloat {
        guard contacts.count == 2, let a = contacts.values.first, let b = contacts.values.dropFirst().first else { return 0 }
        return Self.distance(a, b)
    }

    mutating func begin(_ added: [Int: CGPoint], at time: TimeInterval, viewport: DesktopViewport) -> [InputAction] {
        guard !added.isEmpty else { return [] }
        let wasEmpty = contacts.isEmpty
        if wasEmpty { beganAt = time }
        contacts.merge(added) { old, _ in old }
        if contacts.count == 1, wasEmpty, let point = added.values.first {
            firstPoint = viewport.point(at: point)
            starts = contacts
            phase = firstPoint == nil ? .ignored : .one
            if firstPoint == nil { previousTap = nil }
            return []
        }
        previousTap = nil
        let releases = endRemoteGesture(cancelled: true)
        guard contacts.count == 2, (wasEmpty || phase == .one || phase == .drag),
              contacts.values.allSatisfy({ viewport.point(at: $0) != nil }) else {
            phase = .ignored
            return releases
        }
        phase = .two
        rightTapPossible = true
        starts = contacts
        initialCenter = center
        previousCenter = initialCenter
        initialSpan = span
        previousSpan = initialSpan
        anchor = viewport.point(at: initialCenter)
        return releases
    }

    mutating func move(_ changed: [Int: CGPoint], viewport: inout DesktopViewport) -> [InputAction] {
        for (id, location) in changed where contacts[id] != nil { contacts[id] = location }
        switch phase {
        case .one, .drag:
            guard let location = contacts.values.first, let start = starts.values.first, let firstPoint,
                  let current = viewport.point(at: location, clamp: true) else { return [] }
            if phase == .one {
                guard Self.distance(start, location) > Self.tapSlop else { return [] }
                phase = .drag
                previousTap = nil
                return [.desktop(.dragBegin, at: firstPoint), .desktop(.dragMove, at: current)]
            }
            return [.desktop(.dragMove, at: current)]
        case .two, .scroll, .pinch:
            guard contacts.count == 2, let anchor else { return [] }
            let midpoint = center, separation = span
            var scrollPhase = ScrollPhase.changed
            if phase == .two {
                if contacts.contains(where: { id, p in starts[id].map { Self.distance($0, p) > Self.tapSlop } ?? false }) {
                    rightTapPossible = false
                }
                let spread = abs(separation - initialSpan)
                let travel = Self.distance(midpoint, initialCenter)
                let displacements = contacts.map { id, p in
                    let start = starts[id] ?? p
                    return CGVector(dx: p.x - start.x, dy: p.y - start.y)
                }
                let first = displacements[0], second = displacements[1]
                let movingTogether = first.dx * second.dx + first.dy * second.dy > 0
                if spread > max(8, initialSpan * 0.055), spread > travel * 0.9 {
                    phase = .pinch
                } else if movingTogether, travel > Self.tapSlop {
                    phase = .scroll
                    scrollPhase = .began
                } else { return [] }
            }
            defer { previousCenter = midpoint; previousSpan = separation }
            if phase == .pinch {
                viewport.pinch(from: previousCenter, to: midpoint, scale: previousSpan > 0 ? separation / previousSpan : 1)
                return []
            }
            let delta = CGVector(dx: midpoint.x - previousCenter.x, dy: midpoint.y - previousCenter.y)
            guard delta != .zero else { return [] }
            return [.desktop(.scroll(dx: delta.dx, dy: delta.dy, phase: scrollPhase), at: anchor)]
        case .finishingRightTap:
            if contacts.contains(where: { id, p in starts[id].map { Self.distance($0, p) > Self.tapSlop } ?? false }) {
                phase = .ignored
            }
            return []
        default: return []
        }
    }

    mutating func end(_ lifted: [Int: CGPoint], at time: TimeInterval, viewport: inout DesktopViewport) -> [InputAction] {
        guard !lifted.isEmpty, lifted.keys.contains(where: { contacts[$0] != nil }) else { return [] }
        var actions: [InputAction] = []
        if lifted.contains(where: { contacts[$0.key] != $0.value }) { actions = move(lifted, viewport: &viewport) }
        let before = phase
        if before == .drag, let p = contacts.values.first, let end = viewport.point(at: p, clamp: true) {
            actions.append(.desktop(.dragEnd, at: end))
        } else if before == .scroll { actions += endRemoteGesture(cancelled: false) }
        let rightTap = rightTapPossible && (before == .two || before == .finishingRightTap) && time - beganAt <= 0.38 &&
            contacts.allSatisfy { id, p in starts[id].map { Self.distance($0, p) <= Self.tapSlop } ?? false }
        for id in lifted.keys { contacts.removeValue(forKey: id) }
        guard contacts.isEmpty else {
            phase = rightTap ? .finishingRightTap : .ignored
            return actions
        }
        if before == .one, let location = lifted.values.first, let point = viewport.point(at: location) {
            let double = previousTap.map { time - $0.1 <= 0.34 && Self.distance(location, $0.0) <= 24 } ?? false
            actions.append(.desktop(.click(count: double ? 2 : 1), at: point))
            previousTap = double ? nil : (location, time)
        } else if rightTap, let anchor {
            actions.append(.desktop(.rightClick, at: anchor))
        }
        phase = .idle
        starts.removeAll()
        return actions
    }

    mutating func cancel() -> [InputAction] {
        let releases = endRemoteGesture(cancelled: true)
        self = DesktopGestures()
        return releases
    }

    private func endRemoteGesture(cancelled: Bool) -> [InputAction] {
        if phase == .scroll, let anchor {
            return [.desktop(.scroll(dx: 0, dy: 0, phase: cancelled ? .cancelled : .ended), at: anchor)]
        }
        return phase == .drag ? [.releaseAll] : []
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}
