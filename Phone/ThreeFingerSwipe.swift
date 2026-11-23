import CoreGraphics

/// Classify the three contacts from their positions when the last finger landed.
/// The calling surface owns the contacts until release and emits the result once.
enum ThreeFingerSwipe {
    static func action(from starts: [Int: CGPoint], to current: [Int: CGPoint]) -> InputAction? {
        guard starts.count == 3, current.count == 3 else { return nil }
        let deltas = starts.compactMap { id, origin -> CGVector? in
            guard let point = current[id] else { return nil }
            return CGVector(dx: point.x - origin.x, dy: point.y - origin.y)
        }
        guard deltas.count == 3 else { return nil }
        let meanX = deltas.reduce(0) { $0 + $1.dx } / 3
        let meanY = deltas.reduce(0) { $0 + $1.dy } / 3
        let horizontal = abs(meanX) > abs(meanY)
        let travel = horizontal ? meanX : meanY
        let sideways = horizontal ? meanY : meanX
        guard abs(travel) >= 24, abs(travel) >= 1.5 * abs(sideways) else { return nil }

        // A stationary finger, a pinch or a rotation can also move the centroid.
        // All three fingertips must travel together in the recognized direction.
        let sign: CGFloat = travel > 0 ? 1 : -1
        let together = deltas.allSatisfy { delta in
            let forward = sign * (horizontal ? delta.dx : delta.dy)
            let across = horizontal ? delta.dy : delta.dx
            return forward >= max(12, abs(travel) * 0.4) && forward >= abs(across)
        }
        guard together else { return nil }
        if horizontal { return .navigation(travel > 0 ? .spaceLeft : .spaceRight) }
        return .navigation(travel < 0 ? .missionControl : .appWindows)
    }
}
