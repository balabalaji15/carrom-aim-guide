import Foundation

/// Ready-made piece arrangements used for fallbacks, the demo board and tests.
public enum BoardLayouts {

    /// The standard carrom "flower": queen in the centre, six coins in the inner ring
    /// and twelve in the outer ring, plus the striker on the lower baseline.
    /// Colour counts match the real game: 9 white, 9 black, 1 queen, 1 striker.
    public static func standard(
        coinRadius: Double = BoardMetrics.defaultCoinRadius,
        strikerRadius: Double = BoardMetrics.defaultStrikerRadius,
        strikerPosition: Vec2? = nil,
        size: Double = BoardMetrics.size
    ) -> [CarromPiece] {
        let center = Vec2(size / 2.0, size / 2.0)
        let spacing = coinRadius * 2.0 + max(0.4, coinRadius * 0.025)
        var pieces: [CarromPiece] = []

        pieces.append(CarromPiece(kind: .queen, position: center, radius: coinRadius))

        // Inner ring: six coins touching the queen.
        let innerKinds: [PieceKind] = [.black, .white, .black, .white, .black, .white]
        for index in 0..<6 {
            let angle = Double(index) * (Double.pi / 3.0)
            let position = center + Vec2(cos(angle), sin(angle)) * spacing
            pieces.append(CarromPiece(kind: innerKinds[index], position: position, radius: coinRadius))
        }

        // Outer ring: twelve coins, offset by half a step so they nest into the gaps.
        let outerKinds: [PieceKind] = [
            .black, .white, .black, .white, .black, .white,
            .black, .white, .black, .white, .black, .white
        ]
        for index in 0..<12 {
            let angle = (Double(index) + 0.5) * (Double.pi / 6.0)
            let position = center + Vec2(cos(angle), sin(angle)) * spacing * 2.0
            pieces.append(CarromPiece(kind: outerKinds[index], position: position, radius: coinRadius))
        }

        let strikerStart = strikerPosition ?? Vec2(center.x, (size / BoardMetrics.size) * BoardMetrics.baselineY)
        pieces.append(CarromPiece(kind: .striker, position: strikerStart, radius: strikerRadius))
        return pieces
    }

    /// Adds a single coin at the centre of the board (or nearest free spot).
    public static func makeCoin(
        kind: PieceKind,
        near position: Vec2 = Vec2(500, 500),
        existing: [CarromPiece] = [],
        radius: Double = BoardMetrics.defaultCoinRadius,
        size: Double = BoardMetrics.size
    ) -> CarromPiece {
        var candidate = position.clamped(min: radius, max: size - radius)
        // Spiral outwards until the new piece does not overlap an existing piece.
        var attempt = 0
        let step = radius * 1.4
        while existing.contains(where: { $0.position.distance(to: candidate) < $0.radius + radius + 0.5 }), attempt < 36 {
            attempt += 1
            let ring = Double((attempt + 5) / 6)
            let angle = Double(attempt) * (Double.pi / 3.0)
            candidate = (position + Vec2(cos(angle), sin(angle)) * step * ring).clamped(min: radius, max: size - radius)
        }
        return CarromPiece(kind: kind, position: candidate, radius: radius)
    }
}
