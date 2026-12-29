import XCTest
import CarromEngine

final class AutoAimSolverTests: XCTestCase {

    private let pockets = Pocket.all()

    private func makeStriker(_ x: Double, _ y: Double, radius: Double = 33) -> CarromPiece {
        CarromPiece(kind: .striker, position: Vec2(x, y), radius: radius)
    }

    private func makeCoin(_ x: Double, _ y: Double, kind: PieceKind = .white, radius: Double = 22) -> CarromPiece {
        CarromPiece(kind: kind, position: Vec2(x, y), radius: radius)
    }

    // MARK: Feasible pots

    func testFeasiblePotIntoTopLeftPocket() throws {
        // Coin (500,500) → pocket TL (46,46): u = (-0.7071, -0.7071).
        // Ghost = coin - 55u = (538.89, 538.89). Striker at (700,700) aims straight along u.
        let coin = makeCoin(500, 500)
        let striker = makeStriker(700, 700)
        let plan = AutoAimSolver.plan(
            striker: striker, coins: [coin], targetCoinID: coin.id, pocket: pockets[0], pockets: pockets
        )

        XCTAssertNil(plan.issue)
        XCTAssertTrue(plan.isFeasible)
        let angle = try XCTUnwrap(plan.aimAngle)
        let direction = Vec2(cos(angle), sin(angle))
        XCTAssertEqual(direction.x, -0.70710678, accuracy: 1e-6)
        XCTAssertEqual(direction.y, -0.70710678, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(plan.cutAngleDegrees), 0, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(plan.ghostBall).x, 538.89, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(plan.ghostBall).y, 538.89, accuracy: 0.02)
        XCTAssertEqual(plan.solution?.verdict, .targetPotted(pocketIndex: 0))
    }

    func testEveryFeasiblePlanPotsWhenReplayedByEngine() throws {
        let pocket = pockets[0] // top-left
        let targets = [Vec2(420, 320), Vec2(560, 260), Vec2(300, 520), Vec2(640, 430)]
        let strikers = [Vec2(500, 850), Vec2(200, 700), Vec2(800, 650), Vec2(350, 800), Vec2(650, 800)]

        var feasibleCount = 0
        for targetPosition in targets {
            let coin = makeCoin(targetPosition.x, targetPosition.y)
            for strikerPosition in strikers {
                let striker = makeStriker(strikerPosition.x, strikerPosition.y)
                let plan = AutoAimSolver.plan(
                    striker: striker, coins: [coin], targetCoinID: coin.id, pocket: pocket, pockets: pockets
                )

                if plan.issue == nil {
                    feasibleCount += 1
                    let angle = try XCTUnwrap(plan.aimAngle)
                    let solution = try XCTUnwrap(TrajectoryEngine.compute(ShotRequest(
                        striker: striker,
                        coins: [coin],
                        pockets: pockets,
                        targetCoinID: coin.id,
                        aimAngle: angle,
                        guideLength: 1500,
                        maxRebounds: 0
                    )))
                    XCTAssertEqual(solution.verdict, .targetPotted(pocketIndex: 0), "Feasible plan must pot when replayed")
                    XCTAssertTrue(solution.isTargetPotted)
                } else {
                    XCTAssertFalse(plan.isFeasible)
                    XCTAssertNotEqual(plan.issue, .solverMismatch)
                }
            }
        }
        XCTAssertGreaterThan(feasibleCount, 4, "The sample grid should contain several feasible pots")
    }

    // MARK: Infeasible plans

    func testCoinTooCloseToCushionPutsGhostBallOutOfBounds() {
        // Target near the left cushion at (30, 250) aims at TL; the ghost ball lands at x ≈ 25.7 < 33.
        let coin = makeCoin(30, 250)
        let striker = makeStriker(500, 600)
        let plan = AutoAimSolver.plan(
            striker: striker, coins: [coin], targetCoinID: coin.id, pocket: pockets[0], pockets: pockets
        )
        XCTAssertEqual(plan.issue, .ghostBallOutOfBounds)
        XCTAssertFalse(plan.isFeasible)
        XCTAssertNotNil(plan.aimAngle, "The direction is still useful to display")
        XCTAssertEqual(try XCTUnwrap(plan.ghostBall).x, 25.7, accuracy: 0.3)
    }

    func testStrikerOnWrongSideOfCoinGivesSteepCut() {
        // Striker at (400,400) is on the pocket side of the ghost ball → cut angle is 180°.
        let coin = makeCoin(500, 500)
        let striker = makeStriker(400, 400)
        let plan = AutoAimSolver.plan(
            striker: striker, coins: [coin], targetCoinID: coin.id, pocket: pockets[0], pockets: pockets
        )
        XCTAssertEqual(plan.issue, .cutAngleTooSteep)
        XCTAssertFalse(plan.isFeasible)
        XCTAssertEqual(try XCTUnwrap(plan.cutAngleDegrees), 180, accuracy: 1e-6)
    }

    func testStrikerPathBlockedByAnotherCoin() {
        let coin = makeCoin(500, 500, kind: .queen)
        let blocker = makeCoin(620, 620, kind: .black)
        let striker = makeStriker(700, 700)
        let plan = AutoAimSolver.plan(
            striker: striker, coins: [coin, blocker], targetCoinID: coin.id, pocket: pockets[0], pockets: pockets
        )
        XCTAssertEqual(plan.issue, .strikerPathBlocked(by: blocker.id))
        XCTAssertFalse(plan.isFeasible)
    }

    func testCoinPathBlockedByAnotherCoin() {
        let coin = makeCoin(500, 500, kind: .queen)
        let blocker = makeCoin(300, 300, kind: .black)
        let striker = makeStriker(700, 700)
        let plan = AutoAimSolver.plan(
            striker: striker, coins: [coin, blocker], targetCoinID: coin.id, pocket: pockets[0], pockets: pockets
        )
        XCTAssertEqual(plan.issue, .coinPathBlocked(by: blocker.id))
        XCTAssertFalse(plan.isFeasible)
    }

    func testMissingStrikerOrTarget() {
        let coin = makeCoin(500, 500)
        let notAStriker = CarromPiece(kind: .white, position: Vec2(700, 700), radius: 33)
        XCTAssertEqual(
            AutoAimSolver.plan(striker: notAStriker, coins: [coin], targetCoinID: coin.id, pocket: pockets[0], pockets: pockets).issue,
            .noStriker
        )

        let striker = makeStriker(700, 700)
        XCTAssertEqual(
            AutoAimSolver.plan(striker: striker, coins: [coin], targetCoinID: UUID(), pocket: pockets[0], pockets: pockets).issue,
            .noTarget
        )
        // A striker is never a valid target coin.
        XCTAssertEqual(
            AutoAimSolver.plan(striker: striker, coins: [coin, striker], targetCoinID: striker.id, pocket: pockets[0], pockets: pockets).issue,
            .noTarget
        )
    }

    // MARK: Angles

    func testAngleHelpers() {
        XCTAssertEqual(GeometryMath.normalizeAngle(3 * Double.pi), Double.pi, accuracy: 1e-12)
        XCTAssertEqual(GeometryMath.normalizeAngle(-3 * Double.pi), Double.pi, accuracy: 1e-12)
        XCTAssertEqual(GeometryMath.normalizeAngle(2 * Double.pi + 0.5), 0.5, accuracy: 1e-12)
        XCTAssertEqual(GeometryMath.shortestAngleDelta(from: 3.0, to: -3.0), 2 * Double.pi - 6.0, accuracy: 1e-12)
        XCTAssertEqual(GeometryMath.degrees(fromRadians: Double.pi), 180, accuracy: 1e-12)
        XCTAssertEqual(GeometryMath.radians(fromDegrees: 90), Double.pi / 2, accuracy: 1e-12)

        let rotated = Vec2(1, 0).rotated(by: Double.pi / 2)
        XCTAssertEqual(rotated.x, 0, accuracy: 1e-12)
        XCTAssertEqual(rotated.y, 1, accuracy: 1e-12)

        let distance = GeometryMath.distanceFromPoint(Vec2(0, 5), toSegment: Vec2(-10, 0), Vec2(10, 0))
        XCTAssertEqual(distance, 5, accuracy: 1e-12)
    }
}
