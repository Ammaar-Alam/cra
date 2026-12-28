import CoreGraphics
import Foundation

/// Arc Search's easter egg: the logo on the empty home screen spins like a fidget spinner when
/// flicked, slows down by itself and settles upright with a small bounce.
public enum MobileFidget {
    /// The spin loses speed with this time constant, in seconds.
    public static let friction: Double = 1.4
    /// Slower than this (radians a second) the spin gives way to settling upright.
    public static let restSpeed: Double = 1.2
    /// A flick spins no faster than this.
    public static let maximumSpeed: Double = 60

    /// The angle and speed one frame later. The finger lifts after the frame on screen began, so the first step's time
    /// can be negative: the logo waits for the next one instead of turning back.
    public static func step(angle: Double, speed: Double, elapsed: Double) -> (angle: Double, speed: Double) {
        let elapsed = max(0, elapsed)
        let slowed = speed * exp(-elapsed / friction)
        // The mean of the speed before and after: exact enough for a frame.
        return (angle + (speed + slowed) / 2 * elapsed, slowed)
    }

    public static func isSpinning(speed: Double) -> Bool {
        abs(speed) >= restSpeed
    }

    /// The upright angle the logo settles on: the whole turn it is heading for, or the nearest when it isn't moving.
    public static func restAngle(from angle: Double, speed: Double) -> Double {
        let turn = 2 * Double.pi
        return (angle / turn).rounded(speed == 0 ? .toNearestOrAwayFromZero : speed > 0 ? .up : .down) * turn
    }

    /// The angle and speed one frame later while it settles: a spring (stiffness 120, damping 9) pulls it to `rest`. Solved
    /// exactly, so it moves the same at any frame rate.
    public static func settle(angle: Double, speed: Double, rest: Double, elapsed: Double) -> (angle: Double, speed: Double) {
        let stiffness = 120.0, decay = 9.0 / 2, frequency = (stiffness - decay * decay).squareRoot()
        let elapsed = max(0, elapsed), distance = angle - rest
        let fade = exp(-decay * elapsed), cosine = cos(frequency * elapsed), sine = sin(frequency * elapsed) / frequency
        return (rest + fade * (distance * cosine + (speed + decay * distance) * sine),
                fade * (speed * cosine - (decay * speed + stiffness * distance) * sine))
    }

    /// Too close to `rest` and too slow for anyone to see it move.
    public static func isSettled(angle: Double, speed: Double, rest: Double) -> Bool {
        abs(angle - rest) < 0.001 && abs(speed) < 0.01
    }

    /// The finger's angle round the centre, or nil within 15 pt of it, where a small move is a big turn: a slow drag
    /// across the centre flung the logo round.
    public static func fingerAngle(x: Double, y: Double) -> Double? {
        hypot(x, y) < 15 ? nil : atan2(y, x)
    }

    /// The speed a flick starts with, from how fast the finger went round the centre; none for a slow drag.
    public static func launchSpeed(angularVelocity: Double) -> Double {
        isSpinning(speed: angularVelocity) ? min(maximumSpeed, max(-maximumSpeed, angularVelocity)) : 0
    }

    /// How many quarter turns lie between two angles: one tick of the haptics for each.
    public static func quarterTurns(from: Double, to: Double) -> Int {
        abs(Int((to / (.pi / 2)).rounded(.down)) - Int((from / (.pi / 2)).rounded(.down)))
    }
}
