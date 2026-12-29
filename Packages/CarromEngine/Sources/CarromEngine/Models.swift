import Foundation

/// The four pockets of a carrom board, always ordered clockwise from the top-left.
///
/// Pocket centres are derived from the calibrated board corners: on a carrom board the
/// pockets sit at the four corners of the playing surface. `inset` moves the centre
/// diagonally inward and `radius` is the capture radius used by the physics model.
public struct Pocket: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let index: Int
    public var center: Vec2
    public var radius: Double
    public var name: String
    public var shortName: String

    public var id: Int { index }

    public init(index: Int, center: Vec2, radius: Double, name: String, shortName: String) {
        self.index = index
        self.center = center
        self.radius = radius
        self.name = name
        self.shortName = shortName
    }

    public static func all(
        inset: Double = BoardMetrics.defaultPocketInset,
        radius: Double = BoardMetrics.defaultPocketRadius,
        size: Double = BoardMetrics.size
    ) -> [Pocket] {
        let far = size - inset
        return [
            Pocket(index: 0, center: Vec2(inset, inset), radius: radius, name: "Top Left", shortName: "TL"),
            Pocket(index: 1, center: Vec2(far, inset), radius: radius, name: "Top Right", shortName: "TR"),
            Pocket(index: 2, center: Vec2(far, far), radius: radius, name: "Bottom Right", shortName: "BR"),
            Pocket(index: 3, center: Vec2(inset, far), radius: radius, name: "Bottom Left", shortName: "BL")
        ]
    }

    public static func forIndex(_ index: Int, inset: Double = BoardMetrics.defaultPocketInset, radius: Double = BoardMetrics.defaultPocketRadius) -> Pocket? {
        all(inset: inset, radius: radius).first { $0.index == index }
    }
}

/// The kind of piece on the board.
public enum PieceKind: String, Codable, CaseIterable, Sendable {
    case white
    case black
    case queen
    case striker

    public var isCoin: Bool { self != .striker }

    public var displayName: String {
        switch self {
        case .white: return "White coin"
        case .black: return "Black coin"
        case .queen: return "Queen"
        case .striker: return "Striker"
        }
    }

    public var shortLabel: String {
        switch self {
        case .white: return "W"
        case .black: return "B"
        case .queen: return "Q"
        case .striker: return "S"
        }
    }
}

/// A striker or coin positioned in canonical board units.
public struct CarromPiece: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var kind: PieceKind
    public var position: Vec2
    public var radius: Double

    public init(id: UUID = UUID(), kind: PieceKind, position: Vec2, radius: Double) {
        self.id = id
        self.kind = kind
        self.position = position
        self.radius = radius
    }

    public var isStriker: Bool { kind == .striker }

    /// Clamps the piece so that its full disc stays inside the cushions.
    public mutating func clampToBoard(size: Double = BoardMetrics.size) {
        let limit = max(0, size / 2.0 - 0.001)
        let r = min(max(0, radius), limit)
        position = Vec2(
            GeometryMath.clamp(position.x, r, size - r),
            GeometryMath.clamp(position.y, r, size - r)
        )
    }

    public func clampedToBoard(size: Double = BoardMetrics.size) -> CarromPiece {
        var copy = self
        copy.clampToBoard(size: size)
        return copy
    }

    public func distance(to other: CarromPiece) -> Double {
        position.distance(to: other.position)
    }

    public func overlaps(_ other: CarromPiece, tolerance: Double = 0.5) -> Bool {
        position.distance(to: other.position) < radius + other.radius - tolerance
    }
}
