import Foundation

/// A two-dimensional vector used by every part of the aiming engine.
///
/// The engine deliberately avoids CoreGraphics types so that homography, trajectory
/// and auto-aim logic can be compiled and unit-tested on any platform (including
/// non-Apple hosts). The app converts between `Vec2` and `CGPoint` at the UI boundary.
///
/// Coordinate conventions:
/// - Board space is a square from `(0, 0)` (top-left cushion) to `(1000, 1000)`
///   (bottom-right cushion). The Y axis grows downward, matching UIKit and SwiftUI.
/// - Angles are in radians. `0` points right (`+X`), `+π/2` points down (`+Y`).
public struct Vec2: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    public var lengthSquared: Double { x * x + y * y }

    public var length: Double { (x * x + y * y).squareRoot() }

    public var isFinite: Bool { x.isFinite && y.isFinite }

    /// Unit vector in the same direction, or `.zero` for a degenerate vector.
    public var normalized: Vec2 {
        let len = length
        guard len > 1e-12, len.isFinite else { return .zero }
        return Vec2(x / len, y / len)
    }

    /// Rotated 90° counter-clockwise in a Y-up frame (clockwise in Y-down screens).
    public var perpendicular: Vec2 { Vec2(-y, x) }

    /// Angle of the vector in radians, in `(-π, π]`.
    public var angle: Double { atan2(y, x) }

    public func distance(to other: Vec2) -> Double { (self - other).length }

    public func dot(_ other: Vec2) -> Double { x * other.x + y * other.y }

    public func cross(_ other: Vec2) -> Double { x * other.y - y * other.x }

    public func rotated(by radians: Double) -> Vec2 {
        let c = cos(radians)
        let s = sin(radians)
        return Vec2(x * c - y * s, x * s + y * c)
    }

    public func clamped(min lower: Double, max upper: Double) -> Vec2 {
        Vec2(GeometryMath.clamp(x, lower, upper), GeometryMath.clamp(y, lower, upper))
    }

    public static func + (lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(lhs.x + rhs.x, lhs.y + rhs.y) }
    public static func - (lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(lhs.x - rhs.x, lhs.y - rhs.y) }
    public static func * (lhs: Vec2, rhs: Double) -> Vec2 { Vec2(lhs.x * rhs, lhs.y * rhs) }
    public static func * (lhs: Double, rhs: Vec2) -> Vec2 { Vec2(rhs.x * lhs, rhs.y * lhs) }
    public static func / (lhs: Vec2, rhs: Double) -> Vec2 {
        guard rhs != 0 else { return .zero }
        return Vec2(lhs.x / rhs, lhs.y / rhs)
    }
    public static prefix func - (value: Vec2) -> Vec2 { Vec2(-value.x, -value.y) }
    public static func += (lhs: inout Vec2, rhs: Vec2) { lhs = lhs + rhs }
    public static func -= (lhs: inout Vec2, rhs: Vec2) { lhs = lhs - rhs }
}

/// Small numeric helpers shared across the engine.
public enum GeometryMath {
    public static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        Swift.min(Swift.max(value, lower), upper)
    }

    /// Wraps an angle into `(-π, π]`.
    public static func normalizeAngle(_ angle: Double) -> Double {
        var a = angle.truncatingRemainder(dividingBy: 2 * .pi)
        if a <= -Double.pi { a += 2 * Double.pi }
        if a > Double.pi { a -= 2 * Double.pi }
        return a
    }

    /// Shortest signed rotation that takes `from` to `to`, in `(-π, π]`.
    public static func shortestAngleDelta(from: Double, to: Double) -> Double {
        normalizeAngle(to - from)
    }

    public static func degrees(fromRadians radians: Double) -> Double {
        radians * 180.0 / Double.pi
    }

    public static func radians(fromDegrees degrees: Double) -> Double {
        degrees * Double.pi / 180.0
    }

    /// Shortest distance from a point to a finite line segment.
    public static func distanceFromPoint(_ point: Vec2, toSegment start: Vec2, _ end: Vec2) -> Double {
        let segment = end - start
        let lengthSquared = segment.lengthSquared
        guard lengthSquared > 1e-12 else { return point.distance(to: start) }
        let t = clamp((point - start).dot(segment) / lengthSquared, 0, 1)
        return point.distance(to: start + segment * t)
    }
}
