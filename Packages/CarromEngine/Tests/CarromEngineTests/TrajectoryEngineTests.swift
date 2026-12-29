import XCTest
import CarromEngine

final class TrajectoryEngineTests: XCTestCase {

    // MARK: Helpers

    private let pockets = Pocket.all()

    private func makeStriker(_ x: Double, _ y: Double, radius: Double = 30) -> CarromPiece {
        CarromPiece(kind: .striker, position: Vec2(x, y), radius: radius)
    }

    private func makeCoin(_ x: Double, _ y: Double, kind: PieceKind = .white, radius: Double = 20) -> CarromPiece {
        CarromPiece(kind: kind, position: Vec2(x, y), radius: radius)
    }

    private func makeRequest(
        striker: CarromPiece,
        coins: [CarromPiece] = [],
        aimAngle: Double,
        guideLength: Double = 1000,
        maxRebounds: Int = 0,
        targetID: UUID? = nil,
        predictsCollisions: Bool = true
    ) -> ShotRequest {
        ShotRequest(
            striker: striker,
            coins: coins,
            pockets: pockets,
            targetCoinID: targetID,
            aimAngle: aimAngle,
            guideLength: guideLength,
            maxRebounds: maxRebounds,
            predictsCollisions: predictsCollisions
        )
    }

    private let up = -Double.pi / 2
    private let right = 0.0

    // MARK: Free aim & cushions

    func testFreeAimEndsAtCushionWithoutCoins() throws {
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(striker: makeStriker(500, 850), aimAngle: up)))
        let path = try XCTUnwrap(solution.strikerPath)

        XCTAssertEqual(path.points.count, 2)
        XCTAssertEqual(path.points[0].x, 500, accuracy: 1e-9)
        XCTAssertEqual(path.points[0].y, 850, accuracy: 1e-9)
        XCTAssertEqual(path.points[1].x, 500, accuracy: 1e-9)
        XCTAssertEqual(path.points[1].y, 30, accuracy: 1e-9)
        XCTAssertEqual(path.endReason, .cushion)
        XCTAssertEqual(path.bounceIndices, [1])
        XCTAssertNil(solution.firstHitCoinID)
        XCTAssertNil(solution.coinPath)
        XCTAssertEqual(solution.verdict, .noTarget)
        XCTAssertFalse(solution.isTargetPotted)
    }

    func testGuideLengthTruncatesStraightLine() throws {
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(500, 850), aimAngle: up, guideLength: 200, maxRebounds: 2
        )))
        let path = try XCTUnwrap(solution.strikerPath)
        XCTAssertEqual(path.points.count, 2)
        XCTAssertEqual(path.points[1].y, 650, accuracy: 1e-9)
        XCTAssertEqual(path.endReason, .guideEnd)
        XCTAssertTrue(path.bounceIndices.isEmpty)
    }

    func testDirectCushionReboundReflects() throws {
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(500, 500), aimAngle: right, guideLength: 1000, maxRebounds: 1
        )))
        let path = try XCTUnwrap(solution.strikerPath)
        XCTAssertEqual(path.points.count, 3)
        XCTAssertEqual(path.points[0].x, 500, accuracy: 1e-9)
        XCTAssertEqual(path.points[1].x, 970, accuracy: 1e-9)
        XCTAssertEqual(path.points[1].y, 500, accuracy: 1e-9)
        XCTAssertEqual(path.points[2].x, 30, accuracy: 1e-9)
        XCTAssertEqual(path.points[2].y, 500, accuracy: 1e-9)
        XCTAssertEqual(path.endReason, .cushion)
        XCTAssertEqual(path.bounceIndices, [1, 2])
        XCTAssertTrue(path.isReboundSegment(startingAt: 1))
        XCTAssertFalse(path.isReboundSegment(startingAt: 0))
        XCTAssertEqual(path.totalLength, 470 + 940, accuracy: 1e-6)
    }

    func testReboundDisabledStopsAtFirstCushion() throws {
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(500, 500), aimAngle: right, guideLength: 1000, maxRebounds: 0
        )))
        let path = try XCTUnwrap(solution.strikerPath)
        XCTAssertEqual(path.points.count, 2)
        XCTAssertEqual(path.points[1].x, 970, accuracy: 1e-9)
        XCTAssertEqual(path.bounceIndices, [1])
        XCTAssertFalse(path.isReboundSegment(startingAt: 0))
    }

    func testGuideLengthShorterThanCushionSkipsRebound() throws {
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(500, 500), aimAngle: right, guideLength: 300, maxRebounds: 2
        )))
        let path = try XCTUnwrap(solution.strikerPath)
        XCTAssertEqual(path.points.count, 2)
        XCTAssertEqual(path.points[1].x, 800, accuracy: 1e-9)
        XCTAssertEqual(path.endReason, .guideEnd)
    }

    // MARK: Coin collisions

    func testHeadOnCollisionWithCoin() throws {
        let coin = makeCoin(500, 300)
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(500, 700), coins: [coin], aimAngle: up, targetID: coin.id
        )))

        XCTAssertEqual(solution.firstHitCoinID, coin.id)
        XCTAssertTrue(solution.isTargetHit)
        XCTAssertFalse(solution.isTargetPotted)
        XCTAssertEqual(solution.verdict, .targetHitNotPotted)
        XCTAssertEqual(try XCTUnwrap(solution.ghostBallCenter).x, 500, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(solution.ghostBallCenter).y, 350, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(solution.cutAngleDegrees), 0, accuracy: 1e-6)

        let strikerPath = try XCTUnwrap(solution.strikerPath)
        XCTAssertEqual(strikerPath.points.count, 2, "A head-on striker stops at the ghost ball")
        XCTAssertEqual(strikerPath.hitIndex, 1)
        XCTAssertEqual(strikerPath.points[1].y, 350, accuracy: 1e-9)

        let coinPath = try XCTUnwrap(solution.coinPath)
        XCTAssertEqual(coinPath.points.count, 2)
        XCTAssertEqual(coinPath.points[0].y, 300, accuracy: 1e-9)
        XCTAssertEqual(coinPath.points[1].y, 20, accuracy: 1e-9, "Coin of radius 20 stops at the top cushion")
        XCTAssertEqual(coinPath.points[1].x, 500, accuracy: 1e-9)
        XCTAssertNil(coinPath.pocketIndex)
        XCTAssertEqual(coinPath.endReason, .cushion)
    }

    func testCutShotGeometryAndDeflection() throws {
        // 3-4-5 triangle: striker (500,500) → right, coin (700,470), radii 30 + 20.
        // Contact distance = 200 - 40 = 160 → ghost (660, 500).
        let coin = makeCoin(700, 470)
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(500, 500), coins: [coin], aimAngle: right, targetID: coin.id
        )))

        let ghost = try XCTUnwrap(solution.ghostBallCenter)
        XCTAssertEqual(ghost.x, 660, accuracy: 1e-9)
        XCTAssertEqual(ghost.y, 500, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(solution.cutAngleDegrees), 36.8698976458, accuracy: 1e-6)

        // Coin leaves along normal (0.8, -0.6) and reaches the right cushion x = 980 at y = 260.
        let coinPath = try XCTUnwrap(solution.coinPath)
        XCTAssertEqual(coinPath.points[0].x, 700, accuracy: 1e-9)
        XCTAssertEqual(coinPath.points[0].y, 470, accuracy: 1e-9)
        XCTAssertEqual(coinPath.points[1].x, 980, accuracy: 1e-9)
        XCTAssertEqual(coinPath.points[1].y, 260, accuracy: 1e-9)
        XCTAssertEqual(coinPath.endReason, .cushion)

        // Striker deflects along the tangent (0.6, 0.8): from ghost (660,500) it hits the
        // right cushion for a striker of radius 30 (x = 970) at y = 500 + (310 / 0.6) * 0.8 ≈ 913.33.
        let strikerPath = try XCTUnwrap(solution.strikerPath)
        XCTAssertEqual(strikerPath.points.count, 3)
        XCTAssertEqual(strikerPath.hitIndex, 1)
        XCTAssertEqual(strikerPath.points[2].x, 970, accuracy: 1e-9)
        XCTAssertEqual(strikerPath.points[2].y, 500 + (310.0 / 0.6) * 0.8, accuracy: 1e-9)

        // Deflection is perpendicular to the line of centres (the coin's departure normal).
        let deflection = (strikerPath.points[2] - strikerPath.points[1]).normalized
        let lineOfCentres = (coin.position - ghost).normalized
        XCTAssertEqual(deflection.dot(lineOfCentres), 0, accuracy: 1e-9)
        XCTAssertEqual(deflection.x, 0.6, accuracy: 1e-9)
        XCTAssertEqual(deflection.y, 0.8, accuracy: 1e-9)
    }

    func testClosestCoinIsHitFirst() throws {
        let nearCoin = makeCoin(500, 600)
        let farCoin = makeCoin(500, 300)
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(500, 800), coins: [farCoin, nearCoin], aimAngle: up, targetID: farCoin.id
        )))
        XCTAssertEqual(solution.firstHitCoinID, nearCoin.id)
        XCTAssertEqual(solution.verdict, .hitOtherCoin)
        XCTAssertFalse(solution.isTargetHit)
        XCTAssertEqual(try XCTUnwrap(solution.ghostBallCenter).y, 650, accuracy: 1e-9)
    }

    func testGuideTooShortSkipsCoin() throws {
        let coin = makeCoin(500, 300)
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(500, 700), coins: [coin], aimAngle: up, guideLength: 100, targetID: coin.id
        )))
        XCTAssertNil(solution.firstHitCoinID)
        XCTAssertEqual(solution.verdict, .noCoinHit)
        XCTAssertEqual(try XCTUnwrap(solution.strikerPath).endReason, .guideEnd)
        XCTAssertEqual(try XCTUnwrap(solution.strikerPath).points.count, 2)
    }

    func testCollisionPredictionDisabledIgnoresCoins() throws {
        let coin = makeCoin(500, 300)
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(500, 700), coins: [coin], aimAngle: up, predictsCollisions: false
        )))
        XCTAssertNil(solution.firstHitCoinID)
        XCTAssertNil(solution.coinPath)
        XCTAssertEqual(try XCTUnwrap(solution.strikerPath).points.count, 2)
        XCTAssertEqual(try XCTUnwrap(solution.strikerPath).points[1].y, 30, accuracy: 1e-9)
    }

    // MARK: Potting

    func testPotIntoTopLeftPocket() throws {
        let coin = makeCoin(500, 500)
        let striker = makeStriker(700, 700)
        let angle = atan2(46.0 - 700.0, 46.0 - 700.0)
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: striker, coins: [coin], aimAngle: angle, maxRebounds: 0, targetID: coin.id
        )))

        XCTAssertEqual(solution.firstHitCoinID, coin.id)
        XCTAssertTrue(solution.isTargetHit)
        XCTAssertTrue(solution.isTargetPotted)
        XCTAssertEqual(solution.verdict, .targetPotted(pocketIndex: 0))
        XCTAssertEqual(solution.pottedCoinID, coin.id)
        XCTAssertEqual(solution.pottedPocketIndex, 0)

        let coinPath = try XCTUnwrap(solution.coinPath)
        XCTAssertEqual(coinPath.pocketIndex, 0)
        XCTAssertEqual(coinPath.endReason, .pocket)
        let end = try XCTUnwrap(coinPath.end)
        XCTAssertEqual(end.x, 46, accuracy: 1e-9)
        XCTAssertEqual(end.y, 46, accuracy: 1e-9)

        // The ghost ball lies on the line from the striker through the pocket.
        let ghost = try XCTUnwrap(solution.ghostBallCenter)
        let toGhost = (ghost - striker.position).normalized
        let toPocket = (Vec2(46, 46) - striker.position).normalized
        XCTAssertEqual(toGhost.x, toPocket.x, accuracy: 1e-9)
        XCTAssertEqual(toGhost.y, toPocket.y, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(solution.cutAngleDegrees), 0, accuracy: 1e-6)
    }

    func testBankShotOffLeftCushionIntoTopRightPocket() throws {
        // Coin at (300?) — here (100,500) banking off the left cushion (x = 20) into the
        // top-right pocket. Mirroring the pocket centre (954,46) across x = 20 gives
        // (-914,46); the line from (100,500) to that image crosses x = 20 at y ≈ 464.18.
        let coin = makeCoin(100, 500)
        let pocketCenter = Vec2(954, 46)
        let mirrored = Vec2(20 - (pocketCenter.x - 20), pocketCenter.y)
        let coinDirection = (mirrored - coin.position).normalized
        let strikerStart = coin.position - coinDirection * 150
        let aimAngle = atan2(coinDirection.y, coinDirection.x)
        let striker = makeStriker(strikerStart.x, strikerStart.y)

        let withRebound = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: striker, coins: [coin], aimAngle: aimAngle, maxRebounds: 1, targetID: coin.id
        )))
        XCTAssertEqual(withRebound.pottedCoinID, coin.id)
        XCTAssertEqual(withRebound.pottedPocketIndex, 1)
        XCTAssertEqual(withRebound.verdict, .targetPotted(pocketIndex: 1))
        let path = try XCTUnwrap(withRebound.coinPath)
        XCTAssertEqual(path.points.count, 3)
        XCTAssertEqual(path.bounceIndices, [1])
        XCTAssertEqual(path.points[1].x, 20, accuracy: 1e-6)
        XCTAssertEqual(path.points[1].y, 464.18, accuracy: 0.05)
        XCTAssertEqual(path.points[2].x, pocketCenter.x, accuracy: 1e-9)
        XCTAssertEqual(path.points[2].y, pocketCenter.y, accuracy: 1e-9)
        XCTAssertEqual(path.pocketIndex, 1)
        XCTAssertEqual(path.endReason, .pocket)

        // Without rebound prediction the coin stops at the first cushion.
        let withoutRebound = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: striker, coins: [coin], aimAngle: aimAngle, maxRebounds: 0, targetID: coin.id
        )))
        XCTAssertNil(withoutRebound.pottedCoinID)
        XCTAssertEqual(withoutRebound.verdict, .targetHitNotPotted)
        let stoppedPath = try XCTUnwrap(withoutRebound.coinPath)
        XCTAssertEqual(stoppedPath.points.count, 2)
        XCTAssertEqual(stoppedPath.endReason, .cushion)
    }

    // MARK: Robustness

    func testDegenerateInputsAreRejectedOrClamped() throws {
        XCTAssertNil(TrajectoryEngine.compute(makeRequest(striker: makeStriker(500, 500, radius: 0), aimAngle: right)))
        XCTAssertNil(TrajectoryEngine.compute(makeRequest(striker: makeStriker(500, 500), aimAngle: .nan)))

        // A striker placed outside the board is clamped inside the cushions.
        let solution = try XCTUnwrap(TrajectoryEngine.compute(makeRequest(
            striker: makeStriker(-50, 500, radius: 30), aimAngle: right
        )))
        XCTAssertEqual(solution.strikerStart.x, 30, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(try XCTUnwrap(solution.strikerPath).points.first).x, 30, accuracy: 1e-9)
    }

    func testSolverHelperFirstContactDistance() {
        // Ray from origin along +x, disc at (100, 30) radius 20, moving radius 30 → contact at 100 - 40 = 60.
        let hit = TrajectoryEngine.firstContactDistance(
            from: Vec2(0, 0), direction: Vec2(1, 0), movingRadius: 30, targetCenter: Vec2(100, 30), targetRadius: 20
        )
        XCTAssertEqual(try XCTUnwrap(hit), 60, accuracy: 1e-9)

        // Miss when the perpendicular offset exceeds the combined radius.
        XCTAssertNil(TrajectoryEngine.firstContactDistance(
            from: Vec2(0, 0), direction: Vec2(1, 0), movingRadius: 30, targetCenter: Vec2(100, 51), targetRadius: 20
        ))

        // Disc behind the ray is ignored.
        XCTAssertNil(TrajectoryEngine.firstContactDistance(
            from: Vec2(0, 0), direction: Vec2(1, 0), movingRadius: 30, targetCenter: Vec2(-100, 0), targetRadius: 20
        ))
    }
}
