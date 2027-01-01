import Foundation

/// A magnetic snap target computed by `AlignmentAssist`.
public struct AlignmentSnap: Equatable, Sendable {
    public var coinID: UUID
    public var targetKind: PieceKind
    public var pocketIndex: Int
    public var pocketName: String
    public var pocketShortName: String
    public var aimAngle: Double
    public var cutAngleDegrees: Double
    /// Signed angular offset from the input aim to `aimAngle`, in degrees.
    public var deltaDegrees: Double
    public var score: Double

    public init(
        coinID: UUID,
        targetKind: PieceKind,
        pocketIndex: Int,
        pocketName: String,
        pocketShortName: String,
        aimAngle: Double,
        cutAngleDegrees: Double,
        deltaDegrees: Double,
        score: Double
    ) {
        self.coinID = coinID
        self.targetKind = targetKind
        self.pocketIndex = pocketIndex
        self.pocketName = pocketName
        self.pocketShortName = pocketShortName
        self.aimAngle = aimAngle
        self.cutAngleDegrees = cutAngleDegrees
        self.deltaDegrees = deltaDegrees
        self.score = score
    }
}

/// Magnetic alignment assist for the visual guide.
///
/// When the player drags the aim near the direction of a feasible pot, the UI can lock the guide
/// onto that aim so the line, ghost ball and target path sit exactly on the pot. This only changes
/// the guide's own aim state; it never sends touches, injects input or alters the game.
public enum AlignmentAssist {

    /// Finds the nearest feasible pot direction within `thresholdDegrees` of `currentAimAngle`.
    ///
    /// - Parameters:
    ///   - selectedCoinID / selectedPocketIndex: optional current selection, used as a small tie-break.
    ///   - lockedCoinID / lockedPocketIndex: the candidate currently locked, if any. A wider
    ///     hysteresis window keeps the lock from flickering and lets it release smoothly.
    ///   - thresholdDegrees: half-width of the lock window in degrees (1...12 usually).
    ///   - maximumCutDegrees: steep cuts above this are ignored (0...90).
    /// - Returns: the snap target, or `nil` when no feasible pot is close enough.
    public static func nearestSnap(
        striker: CarromPiece,
        coins: [CarromPiece],
        pockets: [Pocket],
        currentAimAngle: Double,
        selectedCoinID: UUID? = nil,
        selectedPocketIndex: Int? = nil,
        lockedCoinID: UUID? = nil,
        lockedPocketIndex: Int? = nil,
        thresholdDegrees: Double = 5.0,
        maximumCutDegrees: Double = 80.0,
        boardSize: Double = BoardMetrics.size
    ) -> AlignmentSnap? {
        guard striker.kind == .striker,
              striker.radius > 0,
              striker.position.isFinite,
              !pockets.isEmpty,
              currentAimAngle.isFinite,
              thresholdDegrees.isFinite,
              thresholdDegrees > 0,
              coins.contains(where: { $0.kind != .striker && $0.radius > 0 }) else {
            return nil
        }

        let threshold = GeometryMath.clamp(thresholdDegrees, 0.25, 20.0)
        let cutLimit = GeometryMath.clamp(maximumCutDegrees, 0.0, 90.0)
        let hysteresis = threshold * 1.45
        let limit = max(1, coins.count * pockets.count)

        let options = AutoCoach.recommend(
            striker: striker,
            coins: coins,
            pockets: pockets,
            limit: limit,
            previousCoinID: lockedCoinID ?? selectedCoinID,
            previousPocketIndex: lockedPocketIndex ?? selectedPocketIndex,
            boardSize: boardSize
        )
        guard !options.isEmpty else { return nil }

        var best: (option: ShotRecommendation, delta: Double, rank: Double)?
        for option in options {
            guard option.aimAngle.isFinite, option.cutAngleDegrees <= cutLimit + 1e-9 else { continue }
            let deltaRadians = GeometryMath.shortestAngleDelta(from: currentAimAngle, to: option.aimAngle)
            let deltaDegrees = GeometryMath.degrees(fromRadians: deltaRadians)
            let magnitude = abs(deltaDegrees)

            let isLocked = lockedCoinID == option.coinID && lockedPocketIndex == option.pocketIndex
            let isSelected = selectedCoinID == option.coinID && selectedPocketIndex == option.pocketIndex
            let allowed = isLocked ? hysteresis : threshold
            guard magnitude <= allowed + 1e-9 else { continue }

            // Sticky ranking: keep the current lock until the aim clearly leaves its window, and
            // prefer the explicitly selected target/pocket when distances are similar.
            var rank = magnitude
            if isLocked { rank -= hysteresis * 0.45 }
            if isSelected { rank -= threshold * 0.12 }

            if let current = best {
                if rank < current.rank - 1e-9 ||
                    (abs(rank - current.rank) <= 1e-9 && option.score > current.option.score) {
                    best = (option, deltaDegrees, rank)
                }
            } else {
                best = (option, deltaDegrees, rank)
            }
        }

        guard let best else { return nil }
        return AlignmentSnap(
            coinID: best.option.coinID,
            targetKind: best.option.targetKind,
            pocketIndex: best.option.pocketIndex,
            pocketName: best.option.pocketName,
            pocketShortName: best.option.pocketShortName,
            aimAngle: GeometryMath.normalizeAngle(best.option.aimAngle),
            cutAngleDegrees: best.option.cutAngleDegrees,
            deltaDegrees: best.delta,
            score: best.option.score
        )
    }
}
