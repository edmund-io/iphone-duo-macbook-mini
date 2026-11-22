import SwiftUI
import UIKit

@MainActor
final class RemoteSceneState: ObservableObject {
    @Published fileprivate(set) var open = false
    @Published fileprivate(set) var interactive = false
    @Published fileprivate(set) var interactionGeneration = 0
}

/// Own both display modes for the lifetime of this scene. Black is the root background:
/// shielding removes both children from the render/hit-test trees before rotation is forwarded.
final class RemoteRootController: UIViewController {
    private enum Pose { case unknown, closed, open }
    private struct Geometry: Equatable {
        var screen: ObjectIdentifier
        var orientation: UIInterfaceOrientation
        var size: CGSize
        var crease: CGRect
        var windowOnPanel: CGRect
        var panel: CGRect
    }
    private let state = RemoteSceneState()
    private let session = PhoneSession()
    private lazy var desktop = UIHostingController(rootView: LaptopView(session: session, scene: state))
    private let lid = LidArtwork()
    private var pose = Pose.unknown
    private var active = false
    private var wantsLock = true
    private var outerScreen: ObjectIdentifier?
    private var verifiedInnerScreen: ObjectIdentifier?
    private var geometry: Geometry?
    private var link: CADisplayLink?
    private var blackFrames = 0
    private var quietFrames = 0
    private var transition = 0
    private var coordinatorPending = false
    private var settledAngle: CGFloat?
    private var lastAngleMotion: CFTimeInterval = 0
    private var hingeAttached = false
    private var rotationDeadline: CFTimeInterval = 0

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var prefersInterfaceOrientationLocked: Bool { wantsLock }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.isOpaque = true
        addChild(desktop)
        desktop.view.backgroundColor = .black
        desktop.view.frame = view.bounds
        desktop.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        desktop.view.isHidden = true
        view.addSubview(desktop.view)
        desktop.didMove(toParent: self)
        lid.frame = view.bounds
        lid.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lid.isAccessibilityElement = true
        lid.accessibilityLabel = "Closed MacBook lid"
        view.addSubview(lid)
        view.addInteraction(UIHingeInteraction { [weak self] _, update in self?.hingeChanged(update.hinge) })
    }

    func setActive(_ newValue: Bool) {
        guard newValue != active else { return }
        active = newValue
        guard isViewLoaded else { return }
        if !active {
            // Commit a content-free tree before UIKit takes the background snapshot.
            if pose == .open { shield() }
            stopLink()
        } else if pose == .open {
            shield()
        } else if pose == .closed {
            showClosedPanel()
        }
        session.setViewing(active && pose == .open)
    }

    private func hingeChanged(_ hinge: UIHinge?) {
        hingeAttached = hinge != nil
        guard let hinge else {
            // During display migration the old hierarchy can disappear before the new one arrives.
            // Never promote this nil to an open reading.
            if pose == .closed { lid.isHidden = true }
            // A transient nil on an already verified, unchanged inner screen does not
            // invalidate a useful open layout. Actual display/scene changes still rearm it.
            if pose == .open, currentGeometry()?.screen != verifiedInnerScreen { shield() }
            return
        }
        let next: Pose
        switch hinge.status {
        case .closed: next = .closed
        case .partiallyOpen, .fullyOpen: next = .open
        default: return
        }
        if next == .open, link != nil || pose != .open, hinge.angle.isFinite,
           settledAngle.map({ abs($0-hinge.angle) >= 0.025 }) ?? true {
            settledAngle = hinge.angle
            lastAngleMotion = CACurrentMediaTime()
        }
        guard next != pose else {
            if next == .closed { showClosedPanel() }
            return
        }
        pose = next
        transition += 1
        coordinatorPending = false
        state.open = next == .open
        session.setViewing(active && state.open)
        if next == .closed {
            stopLink()
            setLock(true)
            desktop.view.isHidden = true
            state.interactive = false
            state.interactionGeneration += 1
            if desktop.presentedViewController != nil { desktop.dismiss(animated: false) }
            else if presentedViewController != nil { dismiss(animated: false) }
            showClosedPanel()
            settledAngle = nil
        } else {
            blackFrames = 0
            geometry = nil
            shield()
        }
    }

    private func hasDivision(_ current: Geometry) -> Bool {
        let c = current.crease, b = CGRect(origin: .zero, size: current.size)
        return (c.width > c.height && c.midY > b.minY && c.midY < b.maxY) ||
               (c.height > c.width && c.midX > b.minX && c.midX < b.maxX)
    }

    private func showClosedPanel() {
        guard let current = currentGeometry() else { return }
        // Preserve a black inner-display snapshot when a closed update beats the display handoff.
        let stillOnInner = hasDivision(current)
        lid.isHidden = stillOnInner || CACurrentMediaTime() < rotationDeadline || coordinatorPending
        if !stillOnInner { outerScreen = current.screen }
        if lid.isHidden, active { startLink() }
    }

    private func setLock(_ wanted: Bool) {
        guard wantsLock != wanted else { return }
        wantsLock = wanted
        setNeedsUpdateOfPrefersInterfaceOrientationLocked()
    }

    private func shield() {
        if !desktop.view.isHidden {
            session.send(.releaseAll)
            state.interactionGeneration += 1
        }
        state.interactive = false
        UIView.performWithoutAnimation {
            desktop.view.isHidden = true
            lid.isHidden = true
        }
        quietFrames = 0
        if active { startLink() }
    }

    private func startLink() {
        guard link == nil else { return }
        blackFrames = 0
        let tick = CADisplayLink(target: self, selector: #selector(frame))
        link = tick
        tick.add(to: .main, forMode: .common)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        let old = viewIfLoaded?.bounds.size ?? .zero
        let swapsAxes = old != .zero && (old.width > old.height) != (size.width > size.height)
        let duration = coordinator.transitionDuration
        let animated = duration.isFinite && duration > 0
        if animated { rotationDeadline = max(rotationDeadline, CACurrentMediaTime() + duration) }
        if animated || swapsAxes || !coordinator.targetTransform.isIdentity || (pose == .open && link != nil) {
            // Do this before UIKit forwards the transition to children. A 180° turn
            // keeps its bounds. UIKit can deliver completion before the advertised
            // rotation finishes on the display, including while the lid is still closed.
            shield()
            transition += 1
            let event = transition
            coordinatorPending = true
            let registered = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                guard let self, self.transition == event else { return }
                self.coordinatorPending = false
                self.quietFrames = 0
            }
            if !registered { coordinatorPending = false }
        }
        super.viewWillTransition(to: size, with: coordinator)
    }

    func geometryDidChange() {
        if pose == .closed, isViewLoaded { showClosedPanel(); return }
        guard pose == .open, isViewLoaded, let current = currentGeometry() else { return }
        guard geometry != current else { return }
        let previous = geometry
        geometry = current
        if let previous {
            let panelChanged = previous.screen != current.screen
            let turned = previous.orientation != current.orientation
            let swapped = (previous.size.width > previous.size.height) != (current.size.width > current.size.height)
            if panelChanged || turned || swapped { shield() }
            else if link != nil { quietFrames = 0 }
        } else if link == nil { shield() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        geometryDidChange()
    }

    private func currentGeometry() -> Geometry? {
        guard let window = view.window, let scene = window.windowScene, !view.bounds.isEmpty else { return nil }
        let screen = scene.screen
        let crease = view.reservedRegions(kind: .division, options: .includeInactive).first?.frame ?? .zero
        return Geometry(screen: ObjectIdentifier(screen), orientation: scene.effectiveGeometry.interfaceOrientation,
                        size: view.bounds.size, crease: crease,
                        windowOnPanel: screen.fixedCoordinateSpace.convert(window.bounds, from: window),
                        panel: screen.fixedCoordinateSpace.bounds)
    }

    @objc private func frame() {
        guard active, let current = currentGeometry() else { return }
        let now = CACurrentMediaTime()
        // A suspended scene may never receive the old coordinator's completion.
        if coordinatorPending, transitionCoordinator == nil, now >= rotationDeadline {
            coordinatorPending = false
        }
        if pose != .open {
            guard now >= rotationDeadline, !coordinatorPending, transitionCoordinator == nil else { return }
            if pose == .closed { showClosedPanel() }
            if !lid.isHidden || pose == .unknown { stopLink() }
            return
        }
        blackFrames += 1
        if wantsLock {
            // Let a full black scene frame cross a frame boundary before inviting UIKit to rotate.
            if blackFrames >= 2 { setLock(false); quietFrames = 0 }
            return
        }
        guard geometry == current else { geometry = current; quietFrames = 0; return }
        let partial = current.windowOnPanel.width < current.panel.width-1 ||
                      current.windowOnPanel.height < current.panel.height-1
        let reachedInner = outerScreen.map { $0 != current.screen } ?? false
        // A cold full-screen launch must acquire an inner division too. A real split
        // window may lie entirely on one side of the hinge and have no division.
        let eligible = hasDivision(current) || reachedInner || partial
        let liveHinge = hingeAttached || verifiedInnerScreen == current.screen
        guard eligible, liveHinge, !coordinatorPending, transitionCoordinator == nil,
              now >= rotationDeadline, now - lastAngleMotion >= 0.12 else { quietFrames = 0; return }
        quietFrames += 1
        guard quietFrames >= 3 else { return }
        if hasDivision(current) || reachedInner { verifiedInnerScreen = current.screen }
        UIView.performWithoutAnimation { desktop.view.isHidden = false }
        state.interactive = true
        stopLink()
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }
}
