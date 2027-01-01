import XCTest
import CarromEngine

final class AutoCoachTests: XCTestCase {

    private let pockets = Pocket.all()

    func testBestShotIsTheHeadOnPot() throws {
        // Coin A at (300,300) is head-on to the top-left pocket from a striker at (763.1, 763.1).
        // Coin B at (760,250) is pottable to the top-right pocket only with a much steeper cut.
        let striker = CarromPiece(kind: .striker, position: Vec2(763.1, 763.1), radius: 33)
        let coinA = CarromPiece(kind: .white, position: Vec2(300, 300), radius: 22)
        let coinB = CarromPiece(kind: .black, position: Vec2(760, 250), radius: 22)

        let recommendations = AutoCoach.recommend(striker: striker, coins: [coinA, coinB], pockets: pockets, limit: 3)
        XCTAssertGreaterThanOrEqual(recommendations.count, 2)
        XCTAssertEqual(recommendations.first?.coinID, coinA.id)
        XCTAssertEqual(recommendations.first?.pocketIndex, 0)
        XCTAssertEqual(recommendations.first?.targetKind, .white)
        XCTAssertEqual(recommendations.first?.pocketName, "Top Left")

        // Sorted by descending score.
        let scores = recommendations.map(\.score)
        XCTAssertEqual(scores, scores.sorted(by: >))

        for recommendation in recommendations {
            XCTAssertTrue(recommendation.autoAim.isFeasible)
            XCTAssertNil(recommendation.autoAim.issue)
            XCTAssertGreaterThan(recommendation.score, 0)
            XCTAssertLessThanOrEqual(recommendation.cutAngleDegrees, 90)
        }

        // limit is respected.
        let single = AutoCoach.recommend(striker: striker, coins: [coinA, coinB], pockets: pockets, limit: 1)
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single.first?.coinID, coinA.id)
    }

    func testRecommendationTitle() throws {
        let striker = CarromPiece(kind: .striker, position: Vec2(763.1, 763.1), radius: 33)
        let queen = CarromPiece(kind: .queen, position: Vec2(300, 300), radius: 22)
        let recommendation = try XCTUnwrap(
            AutoCoach.recommend(striker: striker, coins: [queen], pockets: pockets, limit: 1).first
        )
        XCTAssertEqual(recommendation.title, "Queen → Top Left")
    }

    func testHysteresisKeepsPreviousChoiceWhenClose() throws {
        // Two identical coins symmetric about the vertical centre line, with the striker
        // on that line and a symmetric pocket pair: both options score the same.
        let striker = CarromPiece(kind: .striker, position: Vec2(500, 850), radius: 33)
        let leftCoin = CarromPiece(kind: .white, position: Vec2(400, 300), radius: 22)
        let rightCoin = CarromPiece(kind: .white, position: Vec2(600, 300), radius: 22)

        let baseline = AutoCoach.recommend(striker: striker, coins: [leftCoin, rightCoin], pockets: pockets, limit: 8)
        XCTAssertFalse(baseline.isEmpty)

        // Pick an option that exists in the baseline, then ask again preferring it.
        let preferred = try XCTUnwrap(baseline.last)
        let withPreference = AutoCoach.recommend(
            striker: striker,
            coins: [leftCoin, rightCoin],
            pockets: pockets,
            limit: 8,
            previousCoinID: preferred.coinID,
            previousPocketIndex: preferred.pocketIndex
        )
        let boosted = try XCTUnwrap(withPreference.first { $0.coinID == preferred.coinID && $0.pocketIndex == preferred.pocketIndex })
        let original = try XCTUnwrap(baseline.first { $0.coinID == preferred.coinID && $0.pocketIndex == preferred.pocketIndex })
        XCTAssertEqual(boosted.score, original.score + 0.06, accuracy: 1e-9)

        // The bonus must never lower the preferred option's rank.
        let baselineIndex = try XCTUnwrap(baseline.firstIndex { $0.coinID == preferred.coinID && $0.pocketIndex == preferred.pocketIndex })
        let boostedIndex = try XCTUnwrap(withPreference.firstIndex { $0.coinID == preferred.coinID && $0.pocketIndex == preferred.pocketIndex })
        XCTAssertLessThanOrEqual(boostedIndex, baselineIndex)

        // Scores stay sorted after the bonus is applied.
        let boostedScores = withPreference.map(\.score)
        for idx in boostedScores.indices.dropLast() {
            XCTAssertGreaterThanOrEqual(boostedScores[idx] + 1e-9, boostedScores[idx + 1])
        }
    }

    func testEmptyOrInvalidInputsReturnNoRecommendations() {
        let striker = CarromPiece(kind: .striker, position: Vec2(500, 850), radius: 33)
        XCTAssertTrue(AutoCoach.recommend(striker: striker, coins: [], pockets: pockets).isEmpty)
        XCTAssertTrue(AutoCoach.recommend(striker: striker, coins: [], pockets: [], limit: 3).isEmpty)
        XCTAssertTrue(AutoCoach.recommend(striker: striker, coins: [], pockets: pockets, limit: 0).isEmpty)

        let coin = CarromPiece(kind: .white, position: Vec2(500, 500), radius: 22)
        let notAStriker = CarromPiece(kind: .black, position: Vec2(500, 850), radius: 33)
        XCTAssertTrue(AutoCoach.recommend(striker: notAStriker, coins: [coin], pockets: pockets).isEmpty)
    }

    // MARK: - Alignment assist

    func testAlignmentAssistSnapsNearFeasiblePot() throws {
        let striker = CarromPiece(kind: .striker, position: Vec2(763.1, 763.1), radius: 33)
        let coin = CarromPiece(kind: .white, position: Vec2(300, 300), radius: 22)
        let base = try XCTUnwrap(AutoCoach.recommend(striker: striker, coins: [coin], pockets: pockets, limit: 1).first)
        let offset = GeometryMath.radians(fromDegrees: 3.0)
        let snap = try XCTUnwrap(
            AlignmentAssist.nearestSnap(
                striker: striker,
                coins: [coin],
                pockets: pockets,
                currentAimAngle: base.aimAngle + offset,
                thresholdDegrees: 5.0
            )
        )
        XCTAssertEqual(snap.coinID, coin.id)
        XCTAssertEqual(snap.pocketIndex, base.pocketIndex)
        XCTAssertEqual(snap.targetKind, .white)
        XCTAssertLessThanOrEqual(abs(snap.deltaDegrees), 5.0 + 1e-9)
        XCTAssertEqual(snap.deltaDegrees, -3.0, accuracy: 1e-6)
        let residual = GeometryMath.shortestAngleDelta(from: snap.aimAngle, to: base.aimAngle)
        XCTAssertEqual(residual, 0, accuracy: 1e-9)
    }

    func testAlignmentAssistReturnsNilWhenAimIsFarFromEveryPot() throws {
        let striker = CarromPiece(kind: .striker, position: Vec2(763.1, 763.1), radius: 33)
        let coin = CarromPiece(kind: .white, position: Vec2(300, 300), radius: 22)
        let base = try XCTUnwrap(AutoCoach.recommend(striker: striker, coins: [coin], pockets: pockets, limit: 1).first)
        let farAngle = base.aimAngle + GeometryMath.radians(fromDegrees: 25.0)
        XCTAssertNil(
            AlignmentAssist.nearestSnap(
                striker: striker,
                coins: [coin],
                pockets: pockets,
                currentAimAngle: farAngle,
                thresholdDegrees: 5.0
            )
        )
    }

    func testAlignmentAssistHysteresisKeepsLockedCandidate() throws {
        let striker = CarromPiece(kind: .striker, position: Vec2(763.1, 763.1), radius: 33)
        let coin = CarromPiece(kind: .white, position: Vec2(300, 300), radius: 22)
        let base = try XCTUnwrap(AutoCoach.recommend(striker: striker, coins: [coin], pockets: pockets, limit: 1).first)
        let justOutside = base.aimAngle + GeometryMath.radians(fromDegrees: 6.5)

        // Without a lock, 6.5° is outside the 5° window.
        XCTAssertNil(
            AlignmentAssist.nearestSnap(
                striker: striker,
                coins: [coin],
                pockets: pockets,
                currentAimAngle: justOutside,
                thresholdDegrees: 5.0
            )
        )
        // While locked, the hysteresis window (5° × 1.45) keeps it.
        let locked = try XCTUnwrap(
            AlignmentAssist.nearestSnap(
                striker: striker,
                coins: [coin],
                pockets: pockets,
                currentAimAngle: justOutside,
                lockedCoinID: coin.id,
                lockedPocketIndex: base.pocketIndex,
                thresholdDegrees: 5.0
            )
        )
        XCTAssertEqual(locked.coinID, coin.id)
        XCTAssertEqual(locked.pocketIndex, base.pocketIndex)

        // Well outside the hysteresis window it releases.
        let far = base.aimAngle + GeometryMath.radians(fromDegrees: 12.0)
        XCTAssertNil(
            AlignmentAssist.nearestSnap(
                striker: striker,
                coins: [coin],
                pockets: pockets,
                currentAimAngle: far,
                lockedCoinID: coin.id,
                lockedPocketIndex: base.pocketIndex,
                thresholdDegrees: 5.0
            )
        )
    }

    func testAlignmentAssistRejectsInvalidInputs() {
        let striker = CarromPiece(kind: .striker, position: Vec2(500, 850), radius: 33)
        let coin = CarromPiece(kind: .white, position: Vec2(300, 300), radius: 22)
        XCTAssertNil(AlignmentAssist.nearestSnap(striker: striker, coins: [], pockets: pockets, currentAimAngle: 0))
        XCTAssertNil(AlignmentAssist.nearestSnap(striker: striker, coins: [coin], pockets: [], currentAimAngle: 0))
        XCTAssertNil(AlignmentAssist.nearestSnap(striker: striker, coins: [coin], pockets: pockets, currentAimAngle: 0, thresholdDegrees: 0))
        XCTAssertNil(AlignmentAssist.nearestSnap(striker: striker, coins: [coin], pockets: pockets, currentAimAngle: .nan))
    }
}
