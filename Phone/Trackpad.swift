import SwiftUI
import UIKit

struct Trackpad: UIViewRepresentable {
    var send: (InputAction) -> Void

    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) { view.send = send }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.cancelInput() }

    final class Surface: UIView {
        var send: (InputAction) -> Void = { _ in }
        private var gestures = GestureEngine()
        private var hold: Timer?
        private var lastSize = CGSize.zero
        private let feedback = UIImpactFeedbackGenerator(style: .light)

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isMultipleTouchEnabled = true
            isAccessibilityElement = true
            accessibilityLabel = "Trackpad"
            accessibilityTraits = .allowsDirectInteraction
            accessibilityHint = "Move with one finger. Tap to click, hold to drag. Use two fingers to scroll or right-click."
        }
        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.size != lastSize {
                cancelInput()
                lastSize = bounds.size
            }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            let points = locations(touches)
            guard !points.isEmpty else { return }
            emit(gestures.begin(points, at: ProcessInfo.processInfo.systemUptime))
            hold?.invalidate()
            guard gestures.isWaitingForHold else { return }
            feedback.prepare()
            let timer = Timer(timeInterval: GestureEngine.holdDuration, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.emit(self.gestures.hold(at: ProcessInfo.processInfo.systemUptime))
            }
            hold = timer
            RunLoop.main.add(timer, forMode: .common)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            emit(gestures.move(locations(touches)))
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            hold?.invalidate()
            emit(gestures.end(locations(touches), at: ProcessInfo.processInfo.systemUptime))
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { cancelInput() }

        func cancelInput() {
            hold?.invalidate()
            hold = nil
            emit(gestures.cancel())
        }

        private func locations(_ touches: Set<UITouch>) -> [Int: CGPoint] {
            Dictionary(uniqueKeysWithValues: touches.filter { $0.type == .direct }.map {
                (Int(bitPattern: ObjectIdentifier($0)), $0.preciseLocation(in: self))
            })
        }

        private func emit(_ actions: [InputAction]) {
            for action in actions {
                send(action)
                switch action {
                case .click, .rightClick, .dragBegin: feedback.impactOccurred()
                default: break
                }
            }
        }
    }
}
