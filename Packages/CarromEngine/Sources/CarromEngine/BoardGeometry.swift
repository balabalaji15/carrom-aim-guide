import Foundation

/// The four corners of the carrom playing surface, listed clockwise from top-left
/// in the coordinate space of the source image (pixels, Y down).
public struct BoardQuad: Equatable, Codable, Sendable {
    public var topLeft: Vec2
    public var topRight: Vec2
    public var bottomRight: Vec2
    public var bottomLeft: Vec2

    public init(topLeft: Vec2, topRight: Vec2, bottomRight: Vec2, bottomLeft: Vec2) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    /// Ordered clockwise: top-left, top-right, bottom-right, bottom-left.
    public var points: [Vec2] { [topLeft, topRight, bottomRight, bottomLeft] }

    public var center: Vec2 {
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        return Vec2(
            (xs.reduce(0, +) / 4.0),
            (ys.reduce(0, +) / 4.0)
        )
    }

    /// Signed shoelace area. Positive for clockwise ordering in a Y-down space.
    public var signedArea: Double {
        let p = points
        var sum = 0.0
        for index in 0..<4 {
            let next = (index + 1) % 4
            sum += p[index].x * p[next].y - p[next].x * p[index].y
        }
        return sum / 2.0
    }

    public var area: Double { abs(signedArea) }

    public var edgeLengths: [Double] {
        let p = points
        return (0..<4).map { p[$0].distance(to: p[($0 + 1) % 4]) }
    }

    public var shortestEdge: Double { edgeLengths.min() ?? 0 }
    public var longestEdge: Double { edgeLengths.max() ?? 0 }

    public var isFinite: Bool { points.allSatisfy(\.isFinite) }

    public var isConvex: Bool {
        let p = points
        guard p.allSatisfy(\.isFinite) else { return false }
        var sign = 0.0
        for index in 0..<4 {
            let a = p[index]
            let b = p[(index + 1) % 4]
            let c = p[(index + 2) % 4]
            let cross = (b - a).cross(c - b)
            if abs(cross) < 1e-9 { return false }
            if sign == 0 {
                sign = cross
            } else if cross * sign < 0 {
                return false
            }
        }
        return true
    }

    /// Builds an ordered quad from four unordered points using the classic
    /// extreme-sum heuristic: top-left minimises `x + y`, bottom-right maximises it,
    /// top-right maximises `x - y` and bottom-left minimises it.
    public static func ordered(from points: [Vec2]) -> BoardQuad? {
        guard points.count == 4, points.allSatisfy(\.isFinite) else { return nil }

        let bySum = points.sorted { ($0.x + $0.y) < ($1.x + $1.y) }
        let topLeft = bySum[0]
        let bottomRight = bySum[3]

        let middle = Array(bySum[1...2])
        let topRight = middle.max { ($0.x - $0.y) < ($1.x - $1.y) } ?? middle[0]
        let bottomLeft = middle.min { ($0.x - $0.y) < ($1.x - $1.y) } ?? middle[1]

        let quad = BoardQuad(topLeft: topLeft, topRight: topRight, bottomRight: bottomRight, bottomLeft: bottomLeft)
        guard quad.isConvex, quad.shortestEdge > 1e-6 else { return nil }
        return quad
    }

    /// A centred square covering `coverage` of the shorter image side.
    /// Used as a starting calibration when automatic detection is unavailable.
    public static func defaultQuad(imageSize: Vec2, coverage: Double = 0.86) -> BoardQuad {
        guard imageSize.x > 0, imageSize.y > 0 else { return BoardQuad(topLeft: .zero, topRight: .zero, bottomRight: .zero, bottomLeft: .zero) }
        let side = min(imageSize.x, imageSize.y) * coverage
        let minX = (imageSize.x - side) / 2.0
        let minY = (imageSize.y - side) / 2.0
        return BoardQuad(
            topLeft: Vec2(minX, minY),
            topRight: Vec2(minX + side, minY),
            bottomRight: Vec2(minX + side, minY + side),
            bottomLeft: Vec2(minX, minY + side)
        )
    }

    public func normalized(in imageSize: Vec2) -> BoardQuad {
        guard imageSize.x > 0, imageSize.y > 0 else { return self }
        func norm(_ p: Vec2) -> Vec2 { Vec2(p.x / imageSize.x, p.y / imageSize.y) }
        return BoardQuad(topLeft: norm(topLeft), topRight: norm(topRight), bottomRight: norm(bottomRight), bottomLeft: norm(bottomLeft))
    }

    public func scaled(to imageSize: Vec2) -> BoardQuad {
        func scale(_ p: Vec2) -> Vec2 { Vec2(p.x * imageSize.x, p.y * imageSize.y) }
        return BoardQuad(topLeft: scale(topLeft), topRight: scale(topRight), bottomRight: scale(bottomRight), bottomLeft: scale(bottomLeft))
    }

    /// Average corner displacement between two quads, in the units of the quads.
    public func meanCornerDistance(to other: BoardQuad) -> Double {
        let a = points
        let b = other.points
        let total = (0..<4).reduce(0.0) { $0 + a[$1].distance(to: b[$1]) }
        return total / 4.0
    }
}

/// Maps between canonical board units and pixel coordinates of a source image.
///
/// Every physics calculation happens in board space so that calibration can change
/// (or auto-detection can jitter slightly) without moving pieces on the board.
public struct BoardGeometry: Equatable, Sendable {
    public let quad: BoardQuad
    public let size: Double
    private let unitToImage: Homography
    private let imageToUnit: Homography

    public init?(quad: BoardQuad, size: Double = BoardMetrics.size) {
        guard size > 0, quad.isConvex, quad.shortestEdge > 1e-6 else { return nil }
        let p = quad.points
        guard let forward = Homography.squareToQuad(p[0], p[1], p[2], p[3]),
              let inverse = forward.inverted() else { return nil }
        self.quad = quad
        self.size = size
        self.unitToImage = forward
        self.imageToUnit = inverse
    }

    /// Board units → image pixels.
    public func imagePoint(fromBoard point: Vec2) -> Vec2 {
        unitToImage.apply(to: Vec2(point.x / size, point.y / size))
    }

    /// Image pixels → board units.
    public func boardPoint(fromImage point: Vec2) -> Vec2 {
        let unit = imageToUnit.apply(to: point)
        return Vec2(unit.x * size, unit.y * size)
    }

    /// Converts a radius measured in image pixels near `point` into board units.
    /// Uses the local scale of the homography so perspective distortion is respected.
    public func boardRadius(atImage point: Vec2, imageRadius: Double) -> Double {
        let center = boardPoint(fromImage: point)
        let right = boardPoint(fromImage: point + Vec2(imageRadius, 0))
        let down = boardPoint(fromImage: point + Vec2(0, imageRadius))
        return (right.distance(to: center) + down.distance(to: center)) / 2.0
    }

    /// Average number of image pixels per board unit (useful for hit-testing and labels).
    public var pixelsPerBoardUnit: Double {
        let vertex = quad.topLeft
        let other = imagePoint(fromBoard: Vec2(size, 0))
        return vertex.distance(to: other) / size
    }

    public var isFinite: Bool { quad.isFinite && unitToImage.isFinite && imageToUnit.isFinite }
}

/// Fixed proportions and defaults for the carrom board model.
public enum BoardMetrics {
    public static let size: Double = 1000
    public static let center = Vec2(500, 500)

    public static let defaultCoinRadius: Double = 24
    public static let defaultStrikerRadius: Double = 33
    public static let defaultPocketRadius: Double = 40
    public static let defaultPocketInset: Double = 46

    public static let minCoinRadius: Double = 14
    public static let maxCoinRadius: Double = 38
    public static let minStrikerRadius: Double = 18
    public static let maxStrikerRadius: Double = 48

    /// Y coordinate of the default striker position on the lower baseline.
    public static let baselineY: Double = 850
    /// Y coordinate of the upper baseline.
    public static let topBaselineY: Double = 150
    /// Offset of each painted baseline from the top / bottom cushions.
    public static let baselineOffset: Double = 150
    public static let standardCoinCount: Int = 19
}
