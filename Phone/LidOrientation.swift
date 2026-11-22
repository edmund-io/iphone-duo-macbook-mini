import SwiftUI
import UIKit

/// UIKit can rotate the inner scene after the hinge has opened. Keep a stationary,
/// featureless cover up until that scene owns the crease and its rotation has finished.
struct OpenTransition: UIViewControllerRepresentable {
    let open: Bool
    let ready: () -> Void

    func makeUIViewController(context: Context) -> Monitor { Monitor() }
    func updateUIViewController(_ monitor: Monitor, context: Context) {
        monitor.ready = ready
        monitor.setOpen(open)
    }
    static func dismantleUIViewController(_ monitor: Monitor, coordinator: ()) { monitor.stop() }

    final class Monitor: UIViewController {
        var ready: (() -> Void)?
        private var isOpen = false
        private var link: CADisplayLink?
        private var openedAt: CFTimeInterval = 0
        private var stableSince: CFTimeInterval = 0
        private var previousSize = CGSize.zero
        private var previousCrease = CGRect.null
        private var rotation = 0
        private var rotating = false

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.isOpaque = false
            view.backgroundColor = .clear
        }

        func setOpen(_ open: Bool) {
            guard open != isOpen else { return }
            isOpen = open
            rotation += 1
            rotating = false
            if open {
                openedAt = CACurrentMediaTime()
                cover()
            } else {
                stop()
                view.backgroundColor = .clear
            }
        }

        private func cover() {
            stableSince = CACurrentMediaTime()
            // UIKit exposes black corners while it rotates the window surface.
            // Matching them also hides the outline of the rotating cover.
            UIView.performWithoutAnimation { view.backgroundColor = .black }
            guard link == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(checkLayout))
            self.link = link
            link.add(to: .main, forMode: .common)
        }

        override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            // Some users finish turning the phone after the hinge has already settled.
            // Cover that later scene rotation too, without interrupting the stream.
            // Handing a window between Duo displays can swap its axes through a
            // resize, even when UIKit reports an identity rotation transform.
            let swapsAxes = previousSize != .zero &&
                (previousSize.width > previousSize.height) != (size.width > size.height)
            guard isOpen, link != nil || swapsAxes || !coordinator.targetTransform.isIdentity else { return }
            rotation += 1
            let current = rotation
            rotating = true
            cover()
            let registered = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                guard let self, self.rotation == current else { return }
                self.rotating = false
                self.stableSince = CACurrentMediaTime()
            }
            if !registered { rotating = false }
        }

        func stop() { link?.invalidate(); link = nil }

        @objc private func checkLayout() {
            guard let window = view.window, let screen = window.windowScene?.screen, !view.bounds.isEmpty else { return }
            let now = CACurrentMediaTime()
            let crease = view.reservedRegions(kind: .division, options: .includeInactive).first?.frame ?? .zero
            let bounds = view.bounds
            let hasCrease = (crease.width > crease.height && crease.midY > bounds.minY && crease.midY < bounds.maxY)
                || (crease.height > crease.width && crease.midX > bounds.minX && crease.midX < bounds.maxX)
            if previousSize != bounds.size || previousCrease != crease {
                previousSize = bounds.size
                previousCrease = crease
                stableSince = now
            }
            let age = now - openedAt
            // A small window on the inner display can legitimately miss the crease.
            // A full-size outer screen can also lack a crease, for as long as iOS
            // takes to hand off the scene. Never reveal the deck there on a timer.
            let panel = screen.fixedCoordinateSpace.bounds
            let windowOnPanel = screen.fixedCoordinateSpace.convert(window.bounds, from: window)
            let partialWindow = windowOnPanel.width < panel.width - 1 || windowOnPanel.height < panel.height - 1
            guard (hasCrease && age >= 0.32) || (partialWindow && age >= 1.4) else { return }
            guard !rotating, view.window?.rootViewController?.transitionCoordinator == nil,
                  now - stableSince >= 0.10 else { return }
            stop()
            UIView.performWithoutAnimation { view.backgroundColor = .clear }
            ready?()
        }
    }
}

struct LidArtwork: UIViewRepresentable {
    func makeUIView(context: Context) -> Artwork { Artwork() }
    func updateUIView(_ view: Artwork, context: Context) { view.setNeedsLayout() }

    final class Artwork: UIView {
        private let metal = CAGradientLayer()
        private let logo = UIImageView(image: UIImage(systemName: "apple.logo"))

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            metal.colors = [0.64, 0.83, 0.74, 0.62].map { UIColor(white: $0, alpha: 1).cgColor }
            metal.locations = [0, 0.38, 0.68, 1]
            layer.addSublayer(metal)
            logo.contentMode = .scaleAspectFit
            logo.tintColor = .white
            logo.layer.shadowColor = UIColor.white.cgColor
            logo.layer.shadowOpacity = 0.92
            logo.layer.shadowRadius = 11
            logo.layer.shadowOffset = .zero
            addSubview(logo)
        }
        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            metal.frame = bounds
            let size = min(bounds.width, bounds.height) * 0.18
            logo.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            logo.center = CGPoint(x: bounds.midX, y: bounds.midY)
            guard let space = window?.windowScene?.screen.fixedCoordinateSpace else { return }
            // Logo local +x runs toward the native portrait top edge of the closed panel.
            let origin = convert(.zero as CGPoint, from: space)
            let right = convert(CGPoint(x: 0, y: -1), from: space)
            let angle = atan2(right.y - origin.y, right.x - origin.x)
            logo.transform = CGAffineTransform(rotationAngle: angle)
            let diagonal = CGPoint(x: (cos(angle) - sin(angle)) * 0.5, y: (sin(angle) + cos(angle)) * 0.5)
            metal.startPoint = CGPoint(x: 0.5 - diagonal.x, y: 0.5 - diagonal.y)
            metal.endPoint = CGPoint(x: 0.5 + diagonal.x, y: 0.5 + diagonal.y)
        }
    }
}
