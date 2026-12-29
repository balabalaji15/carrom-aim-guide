import Foundation

/// Pure, deterministic 2D trajectory prediction for a carrom striker.
///
/// Model assumptions (documented so the guide is honest about what it predicts):
/// - The board is the square `(0...boardSize)²`.
/// - Every piece is a disc; a piece's centre is constrained to
///   `[radius, boardSize - radius]` on both axes (the cushions).
/// - A striker hits a coin when their centre distance equals the sum of radii.
///   The ghost-ball centre is where the striker's centre is at that moment.
/// - Coin–striker impact is an ideal, frictionless, equal-mass collision:
///   the coin leaves along the line of centres and the striker keeps the
///   tangential component of its velocity.
/// - Only the first coin contacted is simulated in detail. Its path is traced
///   through corner pockets and (optionally) cushion rebounds.
/// - No spin, friction, cushion energy loss or multi-coin collisions are modelled.
public enum TrajectoryEngine {

    // MARK: - Public API

    /// Computes the predicted shot for `request`.
    /// Returns `nil` only when the request is geometrically degenerate.
    public static func compute(_ request: ShotRequest) -> ShotSolution? {
        let size = request.boardSize
        guard size > 100, request.aimAngle.isFinite, request.striker.radius > 0 else { return nil }

        let striker = request.striker
        let start = striker.clampedToBoard(size: size).position
        let strikerRadius = striker.radius
        let direction = Vec2(cos(request.aimAngle), sin(request.aimAngle)).normalized
        guard direction.length > 0.5 else { return nil }

        let guideLength = max(0, request.guideLength.isFinite ? request.guideLength : 0)
        let maxRebounds = max(0, min(3, request.maxRebounds))
        let strikerBudget = size * Double(maxRebounds + 2)

        let coins = request.coins.filter {
            $0.kind != .striker && $0.id != striker.id && $0.radius > 0 && $0.position.isFinite
        }

        // 1. Find the first coin along the aim ray that lies within the guide length.
        var contact: (coinIndex: Int, distance: Double)?
        if request.predictsCollisions {
            for (index, coin) in coins.enumerated() {
                guard let distance = firstContactDistance(
                    from: start,
                    direction: direction,
                    movingRadius: strikerRadius,
                    targetCenter: coin.position,
                    targetRadius: coin.radius
                ) else { continue }
                guard distance <= guideLength + 1e-9 else { continue }
                if contact == nil || distance < contact!.distance {
                    contact = (index, distance)
                }
            }
        }

        let cushion = distanceToCushion(from: start, direction: direction, radius: strikerRadius, size: size)

        var strikerPoints: [Vec2] = [start]
        var strikerBounces: [Int] = []
        var hitIndex: Int?
        var ghostBall: Vec2?
        var firstHitCoinID: UUID?
        var coinPath: TrajectoryPath?
        var secondaryCoinPaths: [SecondaryCoinPath] = []
        var pottedCoinID: UUID?
        var pottedPocketIndex: Int?
        var cutAngleDegrees: Double?
        var strikerEndReason: PathEndReason = .guideEnd

        if let contact, contact.distance <= guideLength + 1e-9 {
            // 2a. Coin contact within the guide length.
            let coin = coins[contact.coinIndex]
            let ghost = start + direction * contact.distance
            strikerPoints.append(ghost)
            hitIndex = 1
            ghostBall = ghost
            firstHitCoinID = coin.id
            strikerEndReason = .targetContact

            let normal = (coin.position - ghost).normalized
            if normal.length > 0.5 {
                let cutCosine = GeometryMath.clamp(direction.dot(normal), -1, 1)
                cutAngleDegrees = GeometryMath.degrees(fromRadians: acos(cutCosine))

                let budget = max(strikerBudget, size * 2)
                var visitedIDs: Set<UUID> = [coin.id]
                let traced = traceCoinChain(
                    initialCoin: coin,
                    direction: normal,
                    allCoins: coins,
                    pockets: request.pockets,
                    maxRebounds: maxRebounds,
                    budget: budget,
                    size: size,
                    chainDepth: 0,
                    maxChainDepth: 3,
                    maxSecondaryCoins: 6,
                    visitedIDs: &visitedIDs,
                    predictsCollisions: request.predictsCollisions
                )
                coinPath = traced.primaryPath
                secondaryCoinPaths = traced.secondaryPaths
                if let pocketIndex = traced.primaryPath.pocketIndex {
                    pottedCoinID = coin.id
                    pottedPocketIndex = pocketIndex
                }

                // The striker keeps the tangential component of its velocity.
                let tangent = direction - normal * direction.dot(normal)
                if tangent.length > 0.02 {
                    appendCushionRebounds(
                        points: &strikerPoints,
                        bounceIndices: &strikerBounces,
                        start: ghost,
                        direction: tangent.normalized,
                        radius: strikerRadius,
                        maxRebounds: maxRebounds,
                        size: size,
                        budget: strikerBudget
                    )
                }
            }
        } else if cushion.distance <= guideLength + 1e-9 {
            // 2b. Direct cushion contact within the guide length, then optional rebounds.
            strikerEndReason = .cushion
            appendCushionRebounds(
                points: &strikerPoints,
                bounceIndices: &strikerBounces,
                start: start,
                direction: direction,
                radius: strikerRadius,
                maxRebounds: maxRebounds,
                size: size,
                budget: strikerBudget
            )
        } else {
            // 2c. Guide line simply ends at the configured length.
            strikerPoints.append(start + direction * guideLength)
            strikerEndReason = .guideEnd
        }

        let strikerPath = TrajectoryPath(
            points: strikerPoints,
            bounceIndices: strikerBounces,
            hitIndex: hitIndex,
            pocketIndex: nil,
            endReason: strikerEndReason
        )

        // 3. Evaluate the result relative to the selected target.
        let verdict: ShotVerdict
        if let targetID = request.targetCoinID {
            if let firstHitCoinID {
                if firstHitCoinID == targetID {
                    if pottedCoinID == targetID, let pottedPocketIndex {
                        verdict = .targetPotted(pocketIndex: pottedPocketIndex)
                    } else {
                        verdict = .targetHitNotPotted
                    }
                } else {
                    verdict = .hitOtherCoin
                }
            } else {
                verdict = .noCoinHit
            }
        } else {
            verdict = .noTarget
        }

        let isTargetHit = request.targetCoinID != nil && firstHitCoinID == request.targetCoinID
        let isTargetPotted: Bool
        if case .targetPotted = verdict {
            isTargetPotted = true
        } else {
            isTargetPotted = false
        }

        return ShotSolution(
            strikerStart: start,
            strikerRadius: strikerRadius,
            aimDirection: direction,
            strikerPath: strikerPath,
            firstHitCoinID: firstHitCoinID,
            ghostBallCenter: ghostBall,
            coinPath: coinPath,
            secondaryCoinPaths: secondaryCoinPaths,
            pottedCoinID: pottedCoinID,
            pottedPocketIndex: pottedPocketIndex,
            cutAngleDegrees: cutAngleDegrees,
            verdict: verdict,
            isTargetHit: isTargetHit,
            isTargetPotted: isTargetPotted
        )
    }

    // MARK: - Geometry helpers (also used by AutoAimSolver)

    /// Smallest non-negative distance at which a disc of `movingRadius` moving along
    /// `direction` from `origin` touches a disc at `targetCenter` with `targetRadius`.
    /// Returns `nil` when the ray misses or the discs already overlap.
    public static func firstContactDistance(
        from origin: Vec2,
        direction: Vec2,
        movingRadius: Double,
        targetCenter: Vec2,
        targetRadius: Double
    ) -> Double? {
        let combined = movingRadius + targetRadius
        guard combined > 0 else { return nil }
        let offset = targetCenter - origin
        let projection = offset.dot(direction)
        guard projection > 0 else { return nil }
        let perpendicularSquared = offset.lengthSquared - projection * projection
        let combinedSquared = combined * combined
        guard perpendicularSquared <= combinedSquared else { return nil }
        let halfChord = (combinedSquared - max(0, perpendicularSquared)).squareRoot()
        let distance = projection - halfChord
        guard distance >= -1e-9 else { return nil }
        return max(0, distance)
    }

    /// Distance for a disc of `radius` starting at `origin` to touch a cushion, plus the
    /// inward normal of the cushion that is hit.
    static func distanceToCushion(from origin: Vec2, direction: Vec2, radius: Double, size: Double) -> (distance: Double, normal: Vec2) {
        let lower = radius
        let upper = size - radius
        var best = Double.infinity
        var normal = Vec2.zero

        if direction.x > 1e-12 {
            let t = (upper - origin.x) / direction.x
            if t >= -1e-9, t < best {
                best = max(0, t)
                normal = Vec2(-1, 0)
            }
        } else if direction.x < -1e-12 {
            let t = (lower - origin.x) / direction.x
            if t >= -1e-9, t < best {
                best = max(0, t)
                normal = Vec2(1, 0)
            }
        }

        if direction.y > 1e-12 {
            let t = (upper - origin.y) / direction.y
            if t >= -1e-9, t < best {
                best = max(0, t)
                normal = Vec2(0, -1)
            }
        } else if direction.y < -1e-12 {
            let t = (lower - origin.y) / direction.y
            if t >= -1e-9, t < best {
                best = max(0, t)
                normal = Vec2(0, 1)
            }
        }

        if !best.isFinite {
            return (0, Vec2(-direction.x, -direction.y))
        }
        return (best, normal)
    }

    static func reflect(_ direction: Vec2, normal: Vec2) -> Vec2 {
        direction - normal * (2 * direction.dot(normal))
    }

    /// Finds the first pocket whose capture circle the ray enters.
    static func nearestPocketEntry(from origin: Vec2, direction: Vec2, pockets: [Pocket]) -> (pocket: Pocket, entryDistance: Double)? {
        var best: (pocket: Pocket, entryDistance: Double)?
        for pocket in pockets {
            guard pocket.radius > 0 else { continue }
            let offset = pocket.center - origin
            let projection = offset.dot(direction)
            guard projection > -pocket.radius else { continue }
            let perpendicularSquared = offset.lengthSquared - projection * projection
            let radiusSquared = pocket.radius * pocket.radius
            guard perpendicularSquared <= radiusSquared else { continue }
            let halfChord = (radiusSquared - max(0, perpendicularSquared)).squareRoot()
            let exit = projection + halfChord
            guard exit >= 0 else { continue }
            let entry = max(0, projection - halfChord)
            if best == nil || entry < best!.entryDistance {
                best = (pocket, entry)
            }
        }
        return best
    }

    // MARK: - Path builders

    /// Appends a cushion-bound path starting at `start`. The first leg always ends at a
    /// cushion; up to `maxRebounds` additional reflected legs are added afterwards.
    private static func appendCushionRebounds(
        points: inout [Vec2],
        bounceIndices: inout [Int],
        start: Vec2,
        direction: Vec2,
        radius: Double,
        maxRebounds: Int,
        size: Double,
        budget: Double
    ) {
        var current = start
        var heading = direction
        var remaining = max(0, maxRebounds)
        var spent = 0.0

        while true {
            let leg = distanceToCushion(from: current, direction: heading, radius: radius, size: size)
            var distance = max(0, leg.distance)
            if spent + distance > budget {
                distance = max(0, budget - spent)
                points.append(current + heading * distance)
                return
            }
            let next = current + heading * distance
            points.append(next)
            bounceIndices.append(points.count - 1)
            current = next
            spent += distance

            if remaining <= 0 { return }
            remaining -= 1
            heading = reflect(heading, normal: leg.normal)
        }
    }

    /// Traces a moving coin and recursively follows any secondary coin-to-coin chain impacts.
    private static func traceCoinChain(
        initialCoin: CarromPiece,
        direction: Vec2,
        allCoins: [CarromPiece],
        pockets: [Pocket],
        maxRebounds: Int,
        budget: Double,
        size: Double,
        chainDepth: Int,
        maxChainDepth: Int,
        maxSecondaryCoins: Int,
        visitedIDs: inout Set<UUID>,
        predictsCollisions: Bool
    ) -> (primaryPath: TrajectoryPath, secondaryPaths: [SecondaryCoinPath]) {
        var points: [Vec2] = [initialCoin.position]
        var bounceIndices: [Int] = []
        var secondaryPaths: [SecondaryCoinPath] = []
        var current = initialCoin.position
        var heading = direction.normalized
        guard heading.length > 0.5 else {
            return (TrajectoryPath(points: points, bounceIndices: bounceIndices, endReason: .cushion), [])
        }

        var remaining = max(0, maxRebounds)
        var spent = 0.0
        let radius = initialCoin.radius
        let allowCoinHits = predictsCollisions && chainDepth < maxChainDepth && visitedIDs.count <= maxSecondaryCoins

        while true {
            let cushion = distanceToCushion(from: current, direction: heading, radius: radius, size: size)
            let cushionDistance = max(0, cushion.distance)
            let pocketHit = nearestPocketEntry(from: current, direction: heading, pockets: pockets)
            let pocketDistance = pocketHit?.entryDistance ?? .infinity

            // Check for the closest unvisited stationary coin along this leg.
            var nextCoinHit: (coin: CarromPiece, distance: Double)?
            if allowCoinHits && visitedIDs.count <= maxSecondaryCoins {
                for candidate in allCoins where !visitedIDs.contains(candidate.id) {
                    guard let distance = firstContactDistance(
                        from: current,
                        direction: heading,
                        movingRadius: radius,
                        targetCenter: candidate.position,
                        targetRadius: candidate.radius
                    ) else { continue }
                    if distance < pocketDistance - 1e-6 && distance < cushionDistance - 1e-6 {
                        if nextCoinHit == nil || distance < nextCoinHit!.distance {
                            nextCoinHit = (candidate, distance)
                        }
                    }
                }
            }

            if let coinHit = nextCoinHit {
                if spent + coinHit.distance > budget {
                    points.append(current + heading * max(0, budget - spent))
                    return (TrajectoryPath(points: points, bounceIndices: bounceIndices, endReason: .travelLimit), secondaryPaths)
                }

                let contactPoint = current + heading * coinHit.distance
                points.append(contactPoint)
                let hitIndex = points.count - 1
                spent += coinHit.distance

                let normal = (coinHit.coin.position - contactPoint).normalized
                if normal.length > 0.5 {
                    visitedIDs.insert(coinHit.coin.id)
                    let childResult = traceCoinChain(
                        initialCoin: coinHit.coin,
                        direction: normal,
                        allCoins: allCoins,
                        pockets: pockets,
                        maxRebounds: max(0, maxRebounds - 1),
                        budget: max(size, budget * 0.72),
                        size: size,
                        chainDepth: chainDepth + 1,
                        maxChainDepth: maxChainDepth,
                        maxSecondaryCoins: maxSecondaryCoins,
                        visitedIDs: &visitedIDs,
                        predictsCollisions: predictsCollisions
                    )
                    secondaryPaths.append(
                        SecondaryCoinPath(
                            coinID: coinHit.coin.id,
                            chainDepth: chainDepth + 1,
                            path: childResult.primaryPath,
                            contactPoint: contactPoint,
                            sourceCoinID: initialCoin.id
                        )
                    )
                    secondaryPaths.append(contentsOf: childResult.secondaryPaths)

                    // Continue tracking the impacting coin's tangential deflection if noticeable.
                    let tangent = heading - normal * heading.dot(normal)
                    if tangent.length > 0.12 && spent < budget {
                        var deflectPoints = points
                        var deflectBounces = bounceIndices
                        appendCushionRebounds(
                            points: &deflectPoints,
                            bounceIndices: &deflectBounces,
                            start: contactPoint,
                            direction: tangent.normalized,
                            radius: radius,
                            maxRebounds: min(1, remaining),
                            size: size,
                            budget: min(size * 0.7, budget - spent)
                        )
                        return (
                            TrajectoryPath(
                                points: deflectPoints,
                                bounceIndices: deflectBounces,
                                hitIndex: hitIndex,
                                endReason: .targetContact
                            ),
                            secondaryPaths
                        )
                    }
                }

                return (
                    TrajectoryPath(
                        points: points,
                        bounceIndices: bounceIndices,
                        hitIndex: hitIndex,
                        endReason: .targetContact
                    ),
                    secondaryPaths
                )
            }

            if let pocketHit, pocketHit.entryDistance <= cushionDistance + 1e-9 {
                if spent + pocketHit.entryDistance <= budget {
                    points.append(pocketHit.pocket.center)
                    return (
                        TrajectoryPath(
                            points: points,
                            bounceIndices: bounceIndices,
                            pocketIndex: pocketHit.pocket.index,
                            endReason: .pocket
                        ),
                        secondaryPaths
                    )
                } else {
                    points.append(current + heading * max(0, budget - spent))
                    return (TrajectoryPath(points: points, bounceIndices: bounceIndices, endReason: .travelLimit), secondaryPaths)
                }
            }

            if spent + cushionDistance > budget {
                points.append(current + heading * max(0, budget - spent))
                return (TrajectoryPath(points: points, bounceIndices: bounceIndices, endReason: .travelLimit), secondaryPaths)
            }

            current = current + heading * cushionDistance
            points.append(current)
            bounceIndices.append(points.count - 1)
            spent += cushionDistance

            if remaining <= 0 {
                return (TrajectoryPath(points: points, bounceIndices: bounceIndices, endReason: .cushion), secondaryPaths)
            }
            remaining -= 1
            heading = reflect(heading, normal: cushion.normal)
        }
    }

    private static func coinTrajectory(
        coin: CarromPiece,
        direction: Vec2,
        pockets: [Pocket],
        maxRebounds: Int,
        budget: Double,
        size: Double
    ) -> TrajectoryPath {
        var points: [Vec2] = [coin.position]
        var bounceIndices: [Int] = []
        var current = coin.position
        var heading = direction.normalized
        guard heading.length > 0.5 else {
            return TrajectoryPath(points: points, bounceIndices: bounceIndices, endReason: .cushion)
        }

        var remaining = max(0, maxRebounds)
        var spent = 0.0
        let radius = coin.radius

        while true {
            let cushion = distanceToCushion(from: current, direction: heading, radius: radius, size: size)
            let cushionDistance = max(0, cushion.distance)
            let pocketHit = nearestPocketEntry(from: current, direction: heading, pockets: pockets)

            if let pocketHit, pocketHit.entryDistance <= cushionDistance + 1e-9 {
                if spent + pocketHit.entryDistance <= budget {
                    points.append(pocketHit.pocket.center)
                    return TrajectoryPath(
                        points: points,
                        bounceIndices: bounceIndices,
                        pocketIndex: pocketHit.pocket.index,
                        endReason: .pocket
                    )
                } else {
                    points.append(current + heading * max(0, budget - spent))
                    return TrajectoryPath(points: points, bounceIndices: bounceIndices, endReason: .travelLimit)
                }
            }

            if spent + cushionDistance > budget {
                points.append(current + heading * max(0, budget - spent))
                return TrajectoryPath(points: points, bounceIndices: bounceIndices, endReason: .travelLimit)
            }

            current = current + heading * cushionDistance
            points.append(current)
            bounceIndices.append(points.count - 1)
            spent += cushionDistance

            if remaining <= 0 {
                return TrajectoryPath(points: points, bounceIndices: bounceIndices, endReason: .cushion)
            }
            remaining -= 1
            heading = reflect(heading, normal: cushion.normal)
        }
    }
}
