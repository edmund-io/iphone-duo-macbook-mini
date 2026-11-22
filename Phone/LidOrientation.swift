import UIKit

final class LidArtwork: UIView {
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
