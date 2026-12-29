import Foundation

/// Why an automatic pot plan could not be produced (or `nil` when it can).
public enum AutoAimIssue: Equatable, Sendable {
    case noStriker
    case noTarget
    case ghostBallOutOfBounds
    case cutAngleTooSteep
    case strikerPathBlocked(by: UUID)
    case coinPathBlocked(by: UUID)
    case solverMismatch

    public var message: String {
        switch self {
        case .noStriker:
            return "Select a striker first."
        case .noTarget:
            return "Select a target coin to plan a pot."
        case .ghostBallOutOfBounds:
            return "Too close to the cushion — the striker cannot reach that angle."
        case .cutAngleTooSteep:
            return "Cut angle is over 90° — impossible from this side of the coin."
        case .strikerPathBlocked:
            return "Another coin blocks the striker's path."
        case .coinPathBlocked:
            return "Another coin blocks the target coin's path to the pocket."
        case .solverMismatch:
            return "No direct pot is available from this position."
        }
    }
}

/// Result of solving the aiming direction that pots `target` into `pocket`.
public struct AutoAimResult: Equatable, Sendable {
    /// Direction to aim, when a ghost-ball position can be computed.
    public var aimAngle: Double?
    public var ghostBall: Vec2?
    public var cutAngleDegrees: Double?
    /// `nil` means the direct pot is feasible.
    public var issue: AutoAimIssue?
    /// Reference trajectory computed with a generous guide length.
    public var solution: ShotSolution?

    public init(
        aimAngle: Double? = nil,
        ghostBall: Vec2? = nil,
        cutAngleDegrees: Double? = nil,
        issue: AutoAimIssue? = nil,
        solution: ShotSolution? = nil
    ) {
        self.aimAngle = aimAngle
        self.ghostBall = ghostBall
        self.cutAngleDegrees = cutAngleDegrees
        self.issue = issue
        self.solution = solution
    }

    public var isFeasible: Bool {
        issue == nil && solution?.isTargetPotted == true
    }
}

/// Computes the striker direction required to pot a chosen coin into a chosen pocket.
///
/// Geometry: the coin must leave along `u = normalize(pocket − coin)`. In an equal-mass
/// collision the coin departs along the line of centres, so the striker's centre at
/// contact (the ghost ball) must be at `G = coin − (rStriker + rCoin) · u`.
/// Aiming from the striker's centre `S` toward `G` is therefore the required direction.
public enum AutoAimSolver {

    public static func plan(
        striker: CarromPiece,
        coins: [CarromPiece],
        targetCoinID: UUID,
        pocket: Pocket,
        pockets: [Pocket],
        boardSize: Double = BoardMetrics.size
    ) -> AutoAimResult {
        guard striker.kind == .striker, striker.radius > 0, striker.position.isFinite else {
            return AutoAimResult(issue: .noStriker)
        }
        guard let target = coins.first(where: { $0.id == targetCoinID && $0.kind != .striker && $0.radius > 0 }) else {
            return AutoAimResult(issue: .noTarget)
        }
        guard boardSize > 100 else { return AutoAimResult(issue: .solverMismatch) }

        let start = striker.clampedToBoard(size: boardSize).position
        let strikerRadius = striker.radius
        let coinRadius = target.radius

        let toPocket = pocket.center - target.position
        let coinToPocketDistance = toPocket.length
        guard coinToPocketDistance > 1e-9 else { return AutoAimResult(issue: .noTarget) }
        let directionToPocket = toPocket / coinToPocketDistance

        let gap = strikerRadius + coinRadius
        let ghost = target.position - directionToPocket * gap
        let toGhost = ghost - start
        let strikerToGhostDistance = toGhost.length
        guard strikerToGhostDistance > 1e-9 else {
            return AutoAimResult(issue: .cutAngleTooSteep)
        }

        let aimDirection = toGhost / strikerToGhostDistance
        let aimAngle = atan2(aimDirection.y, aimDirection.x)
        let cutCosine = GeometryMath.clamp(aimDirection.dot(directionToPocket), -1, 1)
        let cutDegrees = GeometryMath.degrees(fromRadians: acos(cutCosine))

        let pocketList = pockets.isEmpty ? [pocket] : pockets
        let reference = TrajectoryEngine.compute(
            ShotRequest(
                striker: striker,
                coins: coins,
                pockets: pocketList,
                targetCoinID: target.id,
                aimAngle: aimAngle,
                guideLength: max(strikerToGhostDistance + gap + 100, boardSize * 1.5),
                maxRebounds: 1,
                predictsCollisions: true,
                boardSize: boardSize
            )
        )

        // The striker's centre must be able to occupy the ghost-ball position.
        let inset = strikerRadius - 1e-6
        let ghostInBounds = ghost.x >= inset && ghost.x <= boardSize - inset && ghost.y >= inset && ghost.y <= boardSize - inset
        guard ghostInBounds else {
            return AutoAimResult(
                aimAngle: aimAngle,
                ghostBall: ghost,
                cutAngleDegrees: cutDegrees,
                issue: .ghostBallOutOfBounds,
                solution: reference
            )
        }

        // A cut angle of 90° or more means the striker would have to pass through the coin.
        guard cutCosine > 1e-6 else {
            return AutoAimResult(
                aimAngle: aimAngle,
                ghostBall: ghost,
                cutAngleDegrees: cutDegrees,
                issue: .cutAngleTooSteep,
                solution: reference
            )
        }

        // Another coin must not be hit on the way to the ghost ball.
        for other in coins where other.id != target.id && other.kind != .striker && other.radius > 0 {
            if let hitDistance = TrajectoryEngine.firstContactDistance(
                from: start,
                direction: aimDirection,
                movingRadius: strikerRadius,
                targetCenter: other.position,
                targetRadius: other.radius
            ), hitDistance < strikerToGhostDistance - 0.5 {
                return AutoAimResult(
                    aimAngle: aimAngle,
                    ghostBall: ghost,
                    cutAngleDegrees: cutDegrees,
                    issue: .strikerPathBlocked(by: other.id),
                    solution: reference
                )
            }
        }

        // Another coin must not sit on the target coin's line to the pocket.
        if let blocker = coinPathBlocker(target: target, pocket: pocket, coins: coins) {
            return AutoAimResult(
                aimAngle: aimAngle,
                ghostBall: ghost,
                cutAngleDegrees: cutDegrees,
                issue: .coinPathBlocked(by: blocker),
                solution: reference
            )
        }

        // Final verification with the same physics the guide renders.
        guard let reference else {
            return AutoAimResult(aimAngle: aimAngle, ghostBall: ghost, cutAngleDegrees: cutDegrees, issue: .solverMismatch, solution: nil)
        }
        if reference.firstHitCoinID != target.id {
            if let blocker = reference.firstHitCoinID {
                return AutoAimResult(
                    aimAngle: aimAngle,
                    ghostBall: ghost,
                    cutAngleDegrees: cutDegrees,
                    issue: .strikerPathBlocked(by: blocker),
                    solution: reference
                )
            }
            return AutoAimResult(aimAngle: aimAngle, ghostBall: ghost, cutAngleDegrees: cutDegrees, issue: .solverMismatch, solution: reference)
        }
        guard reference.pottedCoinID == target.id else {
            return AutoAimResult(aimAngle: aimAngle, ghostBall: ghost, cutAngleDegrees: cutDegrees, issue: .solverMismatch, solution: reference)
        }

        return AutoAimResult(
            aimAngle: aimAngle,
            ghostBall: ghost,
            cutAngleDegrees: cutDegrees,
            issue: nil,
            solution: reference
        )
    }

    /// Returns the first coin (other than the target) that intrudes on the target's
    /// straight path to the pocket, or `nil` when the path is clear.
    static func coinPathBlocker(target: CarromPiece, pocket: Pocket, coins: [CarromPiece]) -> UUID? {
        let start = target.position
        let segment = pocket.center - start
        let length = segment.length
        guard length > 1e-9 else { return nil }
        let direction = segment / length

        var best: (id: UUID, projection: Double)?
        for other in coins where other.id != target.id && other.kind != .striker && other.radius > 0 {
            let relative = other.position - start
            let projection = relative.dot(direction)
            guard projection > 0.5, projection < length + pocket.radius else { continue }
            let perpendicular = abs(relative.cross(direction))
            let clearance = target.radius + other.radius
            if perpendicular < clearance - 0.25 {
                if best == nil || projection < best!.projection {
                    best = (other.id, projection)
                }
            }
        }
        return best?.id
    }
}
