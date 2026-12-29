import Foundation

/// A planar projective transform (3×3 homography).
///
/// The bottom-right matrix element is implicitly `1`, leaving eight degrees of freedom:
///
///     [ a  b  c ]
///     [ d  e  f ]
///     [ g  h  1 ]
///
/// The engine uses homographies to map the canonical carrom board `(0...1000)²`
/// onto the (possibly slightly skewed) board quadrilateral found in a screenshot
/// or camera frame, and back again.
public struct Homography: Equatable, Sendable {
    public var a: Double
    public var b: Double
    public var c: Double
    public var d: Double
    public var e: Double
    public var f: Double
    public var g: Double
    public var h: Double

    public static let identity = Homography(a: 1, b: 0, c: 0, d: 0, e: 1, f: 0, g: 0, h: 0)

    public init(a: Double, b: Double, c: Double, d: Double, e: Double, f: Double, g: Double, h: Double) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.e = e
        self.f = f
        self.g = g
        self.h = h
    }

    /// Builds the homography that maps the unit square corners
    /// `(0,0) → p0`, `(1,0) → p1`, `(1,1) → p2`, `(0,1) → p3`.
    ///
    /// Corners must be listed clockwise starting at the top-left corner:
    /// `p0 = topLeft`, `p1 = topRight`, `p2 = bottomRight`, `p3 = bottomLeft`.
    /// Returns `nil` for degenerate (collinear or non-finite) quadrilaterals.
    public static func squareToQuad(_ p0: Vec2, _ p1: Vec2, _ p2: Vec2, _ p3: Vec2) -> Homography? {
        let points = [p0, p1, p2, p3]
        guard points.allSatisfy({ $0.isFinite }) else { return nil }

        let dx1 = p1.x - p2.x
        let dx2 = p3.x - p2.x
        let dx3 = p0.x - p1.x + p2.x - p3.x
        let dy1 = p1.y - p2.y
        let dy2 = p3.y - p2.y
        let dy3 = p0.y - p1.y + p2.y - p3.y

        if abs(dx3) < 1e-12 && abs(dy3) < 1e-12 {
            // Affine case: parallelogram. Reject collapsed / collinear inputs.
            let affineDet = (p1.x - p0.x) * (p3.y - p0.y) - (p3.x - p0.x) * (p1.y - p0.y)
            guard abs(affineDet) > 1e-9 else { return nil }
            let result = Homography(
                a: p1.x - p0.x,
                b: p3.x - p0.x,
                c: p0.x,
                d: p1.y - p0.y,
                e: p3.y - p0.y,
                f: p0.y,
                g: 0,
                h: 0
            )
            return result.isFinite ? result : nil
        }

        let denominator = dx1 * dy2 - dx2 * dy1
        guard abs(denominator) > 1e-12 else { return nil }

        let g = (dx3 * dy2 - dx2 * dy3) / denominator
        let h = (dx1 * dy3 - dx3 * dy1) / denominator
        let result = Homography(
            a: p1.x - p0.x + g * p1.x,
            b: p3.x - p0.x + h * p3.x,
            c: p0.x,
            d: p1.y - p0.y + g * p1.y,
            e: p3.y - p0.y + h * p3.y,
            f: p0.y,
            g: g,
            h: h
        )
        return result.isFinite ? result : nil
    }

    public var isFinite: Bool {
        [a, b, c, d, e, f, g, h].allSatisfy { $0.isFinite }
    }

    public func apply(to point: Vec2) -> Vec2 {
        let w = g * point.x + h * point.y + 1.0
        guard abs(w) > 1e-12 else { return .zero }
        let x = (a * point.x + b * point.y + c) / w
        let y = (d * point.x + e * point.y + f) / w
        return Vec2(x, y)
    }

    /// Inverts the homography, returning `nil` if the matrix is singular.
    public func inverted() -> Homography? {
        // Cofactor matrix entries.
        let c11 = e - f * h
        let c12 = f * g - d
        let c13 = d * h - e * g
        let c21 = c * h - b
        let c22 = a - c * g
        let c23 = b * g - a * h
        let c31 = b * f - c * e
        let c32 = c * d - a * f
        let c33 = a * e - b * d

        let determinant = a * c11 + b * c12 + c * c13
        guard abs(determinant) > 1e-15, abs(c33) > 1e-15 else { return nil }

        // inverse = adjugate / determinant, normalised so the bottom-right entry is 1.
        let inverse = Homography(
            a: c11 / c33,
            b: c21 / c33,
            c: c31 / c33,
            d: c12 / c33,
            e: c22 / c33,
            f: c32 / c33,
            g: c13 / c33,
            h: c23 / c33
        )
        return inverse.isFinite ? inverse : nil
    }
}
