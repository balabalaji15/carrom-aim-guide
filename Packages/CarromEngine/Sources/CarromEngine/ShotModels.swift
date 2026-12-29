import Foundation

/// A polyline in board coordinates produced by the trajectory engine.
public struct TrajectoryPath: Equatable, Sendable {
    /// Vertices including the starting point.
    public var points: [Vec2]
    /// Indices into `points` at which the path has just bounced off a cushion.
    /// The segment that *starts* at such a vertex is a rebound segment and is drawn dashed.
    public var bounceIndices: [Int]
    /// Striker paths only: index of the ghost-ball centre (first coin contact).
    public var hitIndex: Int?
    /// Coin paths only: index of the pocket that swallowed the coin.
    public var pocketIndex: Int?
    public var endReason: PathEndReason

    public init(
        points: [Vec2],
        bounceIndices: [Int] = [],
        hitIndex: Int? = nil,
        pocketIndex: Int? = nil,
        endReason: PathEndReason = .guideEnd
    ) {
        self.points = points
        self.bounceIndices = bounceIndices
        self.hitIndex = hitIndex
        self.pocketIndex = pocketIndex
        self.endReason = endReason
    }

    public var start: Vec2? { points.first }
    public var end: Vec2? { points.last }

    public var totalLength: Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for index in 0..<(points.count - 1) {
            total += points[index].distance(to: points[index + 1])
        }
        return total
    }

    /// True when the segment starting at `vertexIndex` follows a cushion bounce.
    public func isReboundSegment(startingAt vertexIndex: Int) -> Bool {
        bounceIndices.contains(vertexIndex)
    }
}

public enum PathEndReason: String, Equatable, Sendable {
    case guideEnd
    case targetContact
    case cushion
    case pocket
    case travelLimit
}

/// Everything the trajectory engine needs to predict one shot.
public struct ShotRequest: Equatable, Sendable {
    public var striker: CarromPiece
    /// Coins on the table. Any striker-kind piece is ignored; potted coins should be removed by the caller.
    public var coins: [CarromPiece]
    public var pockets: [Pocket]
    public var targetCoinID: UUID?
    /// Direction the striker travels, in radians (0 = right, +π/2 = down).
    public var aimAngle: Double
    /// Maximum length of the initial straight aiming line, in board units.
    public var guideLength: Double
    /// Maximum number of cushion rebounds to draw after the first contact. 0 disables rebounds.
    public var maxRebounds: Int
    /// When false the striker ray ignores coins and only hits cushions / guide length.
    public var predictsCollisions: Bool
    public var boardSize: Double

    public init(
        striker: CarromPiece,
        coins: [CarromPiece],
        pockets: [Pocket],
        targetCoinID: UUID?,
        aimAngle: Double,
        guideLength: Double,
        maxRebounds: Int,
        predictsCollisions: Bool = true,
        boardSize: Double = BoardMetrics.size
    ) {
        self.striker = striker
        self.coins = coins
        self.pockets = pockets
        self.targetCoinID = targetCoinID
        self.aimAngle = aimAngle
        self.guideLength = guideLength
        self.maxRebounds = maxRebounds
        self.predictsCollisions = predictsCollisions
        self.boardSize = boardSize
    }
}

public enum ShotVerdict: Equatable, Sendable {
    /// The selected target coin was hit first and dropped into a pocket.
    case targetPotted(pocketIndex: Int)
    /// The selected target coin was hit first but did not reach a pocket.
    case targetHitNotPotted
    /// A different coin was hit first.
    case hitOtherCoin
    /// No coin was hit before the guide ended or a cushion was reached.
    case noCoinHit
    /// No target coin is selected.
    case noTarget
}

/// Path predicted for a secondary coin struck by another moving coin in a chain collision.
public struct SecondaryCoinPath: Equatable, Sendable {
    public var coinID: UUID
    /// Depth in the chain: 1 = struck by the first coin, 2 = struck by a depth-1 coin, etc.
    public var chainDepth: Int
    /// Predicted path of this coin (may end at a pocket, cushion, next coin hit, or travel limit).
    public var path: TrajectoryPath
    /// Where the impacting coin's centre was at the moment of contact.
    public var contactPoint: Vec2?
    /// Coin that transferred momentum to this coin.
    public var sourceCoinID: UUID?

    public init(
        coinID: UUID,
        chainDepth: Int,
        path: TrajectoryPath,
        contactPoint: Vec2? = nil,
        sourceCoinID: UUID? = nil
    ) {
        self.coinID = coinID
        self.chainDepth = chainDepth
        self.path = path
        self.contactPoint = contactPoint
        self.sourceCoinID = sourceCoinID
    }
}

/// The complete prediction for one shot, expressed in board coordinates.
public struct ShotSolution: Equatable, Sendable {
    public var strikerStart: Vec2
    public var strikerRadius: Double
    public var aimDirection: Vec2
    /// Path of the striker disc centre: approach → ghost ball → deflection/rebounds.
    public var strikerPath: TrajectoryPath?
    /// The coin that would be contacted first, if any.
    public var firstHitCoinID: UUID?
    /// Centre of the striker at the moment of contact (the classic "ghost ball").
    public var ghostBallCenter: Vec2?
    /// Predicted path of the first contacted coin.
    public var coinPath: TrajectoryPath?
    /// Predicted paths of subsequent coins knocked into motion by chain collisions.
    public var secondaryCoinPaths: [SecondaryCoinPath]
    /// The coin that would be potted by this shot (primary coin, if potted).
    public var pottedCoinID: UUID?
    public var pottedPocketIndex: Int?
    /// Angle between the striker's travel direction and the coin's departure direction.
    public var cutAngleDegrees: Double?
    public var verdict: ShotVerdict

    public var isTargetHit: Bool
    public var isTargetPotted: Bool

    public init(
        strikerStart: Vec2,
        strikerRadius: Double,
        aimDirection: Vec2,
        strikerPath: TrajectoryPath?,
        firstHitCoinID: UUID? = nil,
        ghostBallCenter: Vec2? = nil,
        coinPath: TrajectoryPath? = nil,
        secondaryCoinPaths: [SecondaryCoinPath] = [],
        pottedCoinID: UUID? = nil,
        pottedPocketIndex: Int? = nil,
        cutAngleDegrees: Double? = nil,
        verdict: ShotVerdict,
        isTargetHit: Bool = false,
        isTargetPotted: Bool = false
    ) {
        self.strikerStart = strikerStart
        self.strikerRadius = strikerRadius
        self.aimDirection = aimDirection
        self.strikerPath = strikerPath
        self.firstHitCoinID = firstHitCoinID
        self.ghostBallCenter = ghostBallCenter
        self.coinPath = coinPath
        self.secondaryCoinPaths = secondaryCoinPaths
        self.pottedCoinID = pottedCoinID
        self.pottedPocketIndex = pottedPocketIndex
        self.cutAngleDegrees = cutAngleDegrees
        self.verdict = verdict
        self.isTargetHit = isTargetHit
        self.isTargetPotted = isTargetPotted
    }
}
