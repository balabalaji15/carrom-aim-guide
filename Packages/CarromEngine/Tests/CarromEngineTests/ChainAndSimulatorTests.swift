import XCTest
@testable import CarromEngine

final class ChainAndSimulatorTests: XCTestCase {

    private let pockets = AimSettings().pockets

    func testChainCollisionDetectsSecondCoin() {
        // Striker -> coin1 -> coin2 lined up vertically toward top cushion.
        let striker = CarromPiece(kind: .striker, position: Vec2(500, 820), radius: 33)
        let coin1 = CarromPiece(kind: .white, position: Vec2(500, 560), radius: 22)
        let coin2 = CarromPiece(kind: .black, position: Vec2(500, 420), radius: 22)

        let request = ShotRequest(
            striker: striker,
            coins: [coin1, coin2],
            pockets: pockets,
            targetCoinID: coin1.id,
            aimAngle: -Double.pi / 2,
            guideLength: 900,
            maxRebounds: 1,
            predictsCollisions: true
        )

        let solution = TrajectoryEngine.compute(request)
        XCTAssertNotNil(solution)
        XCTAssertEqual(solution?.firstHitCoinID, coin1.id)
        XCTAssertEqual(solution?.secondaryCoinPaths.count, 1)
        XCTAssertEqual(solution?.secondaryCoinPaths.first?.coinID, coin2.id)
        XCTAssertEqual(solution?.secondaryCoinPaths.first?.chainDepth, 1)
        XCTAssertEqual(solution?.secondaryCoinPaths.first?.sourceCoinID, coin1.id)
    }

    func testThreeCoinChainReaction() {
        let striker = CarromPiece(kind: .striker, position: Vec2(500, 860), radius: 33)
        let coin1 = CarromPiece(kind: .white, position: Vec2(500, 620), radius: 22)
        let coin2 = CarromPiece(kind: .black, position: Vec2(500, 500), radius: 22)
        let coin3 = CarromPiece(kind: .queen, position: Vec2(500, 380), radius: 22)

        let request = ShotRequest(
            striker: striker,
            coins: [coin1, coin2, coin3],
            pockets: pockets,
            targetCoinID: coin1.id,
            aimAngle: -Double.pi / 2,
            guideLength: 900,
            maxRebounds: 1,
            predictsCollisions: true
        )

        let solution = TrajectoryEngine.compute(request)
        XCTAssertEqual(solution?.secondaryCoinPaths.count, 2)
        XCTAssertEqual(solution?.secondaryCoinPaths.map(\.coinID), [coin2.id, coin3.id])
        XCTAssertEqual(solution?.secondaryCoinPaths.map(\.chainDepth), [1, 2])
    }

    func testBoardSimulatorTransfersMomentumAndStops() {
        let striker = CarromPiece(kind: .striker, position: Vec2(500, 820), radius: 33)
        let coin = CarromPiece(kind: .white, position: Vec2(500, 560), radius: 22)

        var state = BoardSimulator.initialState(pieces: [striker, coin], aimAngle: -Double.pi / 2, power: 0.75)
        var coinMoved = false
        var steps = 0
        var stillMoving = true

        while stillMoving && steps < 600 {
            let result = BoardSimulator.step(state: state, dt: 1.0 / 60.0, pockets: pockets)
            state = result.pieces
            stillMoving = result.isMoving
            steps += 1
            if let movedCoin = state.first(where: { $0.piece.id == coin.id }),
               movedCoin.piece.position.distance(to: coin.position) > 20 {
                coinMoved = true
            }
        }

        XCTAssertTrue(coinMoved, "Expected the struck coin to move forward.")
        XCTAssertFalse(stillMoving, "Expected pieces to come to rest due to friction.")
    }

    func testBoardSimulatorCapturesPocketedCoin() {
        let coin = CarromPiece(kind: .white, position: Vec2(120, 120), radius: 22)
        let striker = CarromPiece(kind: .striker, position: Vec2(260, 260), radius: 33)

        // Aim striker straight toward the coin and top-left pocket.
        let angle = atan2(coin.position.y - striker.position.y, coin.position.x - striker.position.x)
        var state = BoardSimulator.initialState(pieces: [striker, coin], aimAngle: angle, power: 0.85)
        var pottedIDs: [UUID] = []

        for _ in 0..<240 {
            let result = BoardSimulator.step(state: state, dt: 1.0 / 60.0, pockets: pockets)
            state = result.pieces
            pottedIDs.append(contentsOf: result.pottedCoins.map(\.id))
            if !result.isMoving { break }
        }

        XCTAssertTrue(pottedIDs.contains(coin.id), "Expected the coin near the top-left pocket to be potted.")
    }
}
