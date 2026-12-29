import Foundation

/// A ranked pot suggestion produced by `AutoCoach`.
public struct ShotRecommendation: Equatable, Sendable, Identifiable {
    public var coinID: UUID
    public var targetKind: PieceKind
    public var pocketIndex: Int
    public var pocketName: String
    public var pocketShortName: String
    public var aimAngle: Double
    public var cutAngleDegrees: Double
    public var score: Double
    public var autoAim: AutoAimResult

    public var id: UUID { coinID }

    public init(
        coinID: UUID,
        targetKind: PieceKind,
        pocketIndex: Int,
        pocketName: String,
        pocketShortName: String,
        aimAngle: Double,
        cutAngleDegrees: Double,
        score: Double,
        autoAim: AutoAimResult
    ) {
        self.coinID = coinID
        self.targetKind = targetKind
        self.pocketIndex = pocketIndex
        self.pocketName = pocketName
        self.pocketShortName = pocketShortName
        self.aimAngle = aimAngle
        self.cutAngleDegrees = cutAngleDegrees
        self.score = score
        self.autoAim = autoAim
    }

    /// Human readable summary such as "Queen → Top Left · 12° cut".
    public var title: String {
        "\(targetKind.displayName) → \(pocketName)"
    }
}

/// Scores every feasible coin × pocket combination and returns the best pot options.
///
/// Used by the "Best shot" sheet in the Aim Assistant and by the live auto-coach
/// (where the user cannot touch the game through the guide).
public enum AutoCoach {

    public static func recommend(
        striker: CarromPiece,
        coins: [CarromPiece],
        pockets: [Pocket],
        limit: Int = 3,
        previousCoinID: UUID? = nil,
        previousPocketIndex: Int? = nil,
        boardSize: Double = BoardMetrics.size
    ) -> [ShotRecommendation] {
        guard limit > 0, striker.kind == .striker, !pockets.isEmpty else { return [] }
        let strikerPosition = striker.clampedToBoard(size: boardSize).position

        var options: [ShotRecommendation] = []
        for coin in coins where coin.kind != .striker && coin.radius > 0 && coin.position.isFinite {
            for pocket in pockets {
                let result = AutoAimSolver.plan(
                    striker: striker,
                    coins: coins,
                    targetCoinID: coin.id,
                    pocket: pocket,
                    pockets: pockets,
                    boardSize: boardSize
                )
                guard result.isFeasible, let ghost = result.ghostBall, let cutDegrees = result.cutAngleDegrees else { continue }

                let cutCosine = max(0, cos(GeometryMath.radians(fromDegrees: cutDegrees)))
                let coinDistance = coin.position.distance(to: pocket.center)
                let strikerDistance = strikerPosition.distance(to: ghost)
                let coinScore = 1 - min(1, coinDistance / (boardSize * 0.7))
                let strikerScore = 1 - min(1, strikerDistance / (boardSize * 0.95))
                var score = 0.62 * cutCosine + 0.22 * coinScore + 0.16 * strikerScore

                // Small hysteresis bonus so live recommendations do not flicker between
                // near-equal options while the board is static.
                if coin.id == previousCoinID && pocket.index == previousPocketIndex {
                    score += 0.06
                }

                options.append(
                    ShotRecommendation(
                        coinID: coin.id,
                        targetKind: coin.kind,
                        pocketIndex: pocket.index,
                        pocketName: pocket.name,
                        pocketShortName: pocket.shortName,
                        aimAngle: result.aimAngle ?? 0,
                        cutAngleDegrees: cutDegrees,
                        score: score,
                        autoAim: result
                    )
                )
            }
        }

        return Array(
            options.sorted { lhs, rhs in
                if abs(lhs.score - rhs.score) > 1e-9 { return lhs.score > rhs.score }
                if abs(lhs.cutAngleDegrees - rhs.cutAngleDegrees) > 1e-9 { return lhs.cutAngleDegrees < rhs.cutAngleDegrees }
                if lhs.coinID.uuidString != rhs.coinID.uuidString { return lhs.coinID.uuidString < rhs.coinID.uuidString }
                return lhs.pocketIndex < rhs.pocketIndex
            }
            .prefix(limit)
        )
    }
}
