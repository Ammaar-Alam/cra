import CraCore
import UIKit

/// The mark on the empty home screen. Arc Search's spins like a fidget spinner when flicked;
/// so does this one (`MobileFidget` has the physics).
final class FidgetLogoView: UIImageView {
    private var angle = 0.0
    private var speed = 0.0
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    /// The upright angle it is settling on, once it has slowed down.
    private var rest: Double?
    /// Nil while the finger is at the centre, where it has no angle.
    private var lastTouchAngle: Double?
    private var lastTouchTime: CFTimeInterval = 0
    private var fingerSpeed = 0.0
    private let tick = UISelectionFeedbackGenerator()

    override init(image: UIImage?) {
        super.init(image: image)
        isUserInteractionEnabled = true
        contentMode = .scaleAspectFit
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))
        accessibilityIdentifier = "logo"
        isAccessibilityElement = true
        accessibilityLabel = "Cra"
        if LaunchOptions.value("CraTraceLogo") == "YES" {
            CADisplayLink(target: self, selector: #selector(trace)).add(to: .main, forMode: .common)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// How far the logo has been turned, in whole and part turns (for tests and VoiceOver).
    override var accessibilityValue: String? {
        get {
            if let drawn { return drawn.map { String(format: "%.3f", $0) }.joined(separator: " ") }
            return L10n.tr("\(String(format: "%.1f", abs(angle) / (2 * .pi))) turns")
        }
        set {}
    }

    /// For `-CraTraceLogo`: the angles the logo was drawn at, one for every frame it moved, in
    /// radians and counting whole turns; nil without the option.
    private var drawn: [Double]?

    @objc private func trace() {
        let shown = (layer.presentation() ?? layer).value(forKeyPath: "transform.rotation.z") as? Double ?? 0
        guard let last = drawn?.last else { return drawn = [shown] }
        let moved = (shown - last).remainder(dividingBy: 2 * .pi)
        if abs(moved) > 1e-4 { drawn?.append(last + moved) }
    }

    private func touchAngle(_ pan: UIPanGestureRecognizer) -> Double? {
        guard let superview else { return nil }
        let point = pan.location(in: superview)
        return MobileFidget.fingerAngle(x: point.x - center.x, y: point.y - center.y)
    }

    private func turn(to newAngle: Double) {
        let quarters = MobileFidget.quarterTurns(from: angle, to: newAngle)
        if quarters > 0 { tick.selectionChanged() }
        angle = newAngle
        draw()
    }

    private func draw() {
        layer.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(angle)))
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        let now = CACurrentMediaTime()
        switch pan.state {
        case .began:
            link?.invalidate()
            link = nil
            rest = nil
            lastTouchAngle = touchAngle(pan)
            lastTouchTime = now
            fingerSpeed = 0
        case .changed:
            guard let current = touchAngle(pan) else {
                lastTouchAngle = nil
                fingerSpeed = 0
                return
            }
            // The short way round between two readings of the finger's angle.
            var delta = current - (lastTouchAngle ?? current)
            if delta > .pi { delta -= 2 * .pi } else if delta < -.pi { delta += 2 * .pi }
            let elapsed = max(0.001, now - lastTouchTime)
            fingerSpeed = fingerSpeed * 0.5 + (delta / elapsed) * 0.5
            lastTouchAngle = current
            lastTouchTime = now
            turn(to: angle + delta)
        case .ended, .cancelled:
            speed = MobileFidget.launchSpeed(angularVelocity: now - lastTouchTime < 0.1 ? fingerSpeed : 0)
            lastTick = now
            let link = CADisplayLink(target: self, selector: #selector(spin(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        default: break
        }
    }

    @objc private func spin(_ link: CADisplayLink) {
        let elapsed = min(0.05, link.timestamp - lastTick)
        lastTick = link.timestamp
        if let rest { return settle(on: rest, elapsed: elapsed) }
        guard MobileFidget.isSpinning(speed: speed) else {
            let rest = MobileFidget.restAngle(from: angle, speed: speed)
            self.rest = rest
            return settle(on: rest, elapsed: elapsed)
        }
        let next = MobileFidget.step(angle: angle, speed: speed, elapsed: elapsed)
        speed = next.speed
        turn(to: next.angle)
    }

    /// Slow enough: come upright with a small bounce. Not a Core Animation spring: a finger catching the logo needs the
    /// angle it is drawn at, and in the first frame the layer could give the one it rests at (#3015).
    private func settle(on rest: Double, elapsed: Double) {
        (angle, speed) = MobileFidget.settle(angle: angle, speed: speed, rest: rest, elapsed: elapsed)
        if MobileFidget.isSettled(angle: angle, speed: speed, rest: rest) {
            (angle, speed) = (rest, 0)
            self.rest = nil
            link?.invalidate()
            link = nil
        }
        draw()
    }
}

/// A view that takes no touches itself, only its subviews do: the page container, so that the
/// logo and the dots under it can be played with while no page is open.
/// Unclipped, it also takes a touch on a subview lying outside its bounds: the tab a bar swipe
/// brings in rides beside the page, outside the container, and is used as soon as it shows.
final class PassthroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if super.point(inside: point, with: event) { return true }
        guard !clipsToBounds else { return false }
        return subviews.contains { !$0.isHidden && $0.alpha > 0.01 && $0.isUserInteractionEnabled && $0.frame.contains(point) }
    }
}
