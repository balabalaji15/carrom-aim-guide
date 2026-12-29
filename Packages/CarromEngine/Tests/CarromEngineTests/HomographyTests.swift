import XCTest
import CarromEngine

final class HomographyTests: XCTestCase {

    func testIdentityLeavesPointsUnchanged() {
        let point = Vec2(0.37, 0.81)
        let mapped = Homography.identity.apply(to: point)
        XCTAssertEqual(mapped.x, point.x, accuracy: 1e-12)
        XCTAssertEqual(mapped.y, point.y, accuracy: 1e-12)
    }

    func testSquareToQuadMapsAllFourCorners() throws {
        let p0 = Vec2(110, 90)
        let p1 = Vec2(890, 130)
        let p2 = Vec2(860, 930)
        let p3 = Vec2(140, 900)
        let homography = try XCTUnwrap(Homography.squareToQuad(p0, p1, p2, p3))

        let checks: [(Vec2, Vec2)] = [
            (Vec2(0, 0), p0),
            (Vec2(1, 0), p1),
            (Vec2(1, 1), p2),
            (Vec2(0, 1), p3)
        ]
        for (input, expected) in checks {
            let mapped = homography.apply(to: input)
            XCTAssertEqual(mapped.x, expected.x, accuracy: 1e-6)
            XCTAssertEqual(mapped.y, expected.y, accuracy: 1e-6)
        }
    }

    func testSkewedHomographyAndInverseRoundTrip() throws {
        let quad = BoardQuad(
            topLeft: Vec2(120, 80),
            topRight: Vec2(900, 160),
            bottomRight: Vec2(820, 960),
            bottomLeft: Vec2(60, 880)
        )
        let p = quad.points
        let forward = try XCTUnwrap(Homography.squareToQuad(p[0], p[1], p[2], p[3]))
        let inverse = try XCTUnwrap(forward.inverted())

        let samples: [Vec2] = [
            Vec2(0.5, 0.5), Vec2(0.1, 0.9), Vec2(0.83, 0.27), Vec2(0.0, 0.0), Vec2(1.0, 0.65), Vec2(0.42, 1.0)
        ]
        for sample in samples {
            let roundTripped = inverse.apply(to: forward.apply(to: sample))
            XCTAssertEqual(roundTripped.x, sample.x, accuracy: 1e-6)
            XCTAssertEqual(roundTripped.y, sample.y, accuracy: 1e-6)
        }
    }

    func testAffinePathForParallelogram() throws {
        let homography = try XCTUnwrap(Homography.squareToQuad(
            Vec2(10, 20), Vec2(110, 20), Vec2(110, 120), Vec2(10, 120)
        ))
        XCTAssertEqual(homography.g, 0, accuracy: 1e-12)
        XCTAssertEqual(homography.h, 0, accuracy: 1e-12)
        let mapped = homography.apply(to: Vec2(0.25, 0.75))
        XCTAssertEqual(mapped.x, 35, accuracy: 1e-9)
        XCTAssertEqual(mapped.y, 95, accuracy: 1e-9)
    }

    func testDegenerateQuadsReturnNil() {
        // All points identical.
        XCTAssertNil(Homography.squareToQuad(Vec2(5, 5), Vec2(5, 5), Vec2(5, 5), Vec2(5, 5)))
        // Collinear points.
        XCTAssertNil(Homography.squareToQuad(Vec2(0, 0), Vec2(1, 0), Vec2(2, 0), Vec2(3, 0)))
        // Non-finite input.
        XCTAssertNil(Homography.squareToQuad(Vec2(0, 0), Vec2(.nan, 0), Vec2(1, 1), Vec2(0, 1)))
    }

    func testSingularMatrixHasNoInverse() {
        let singular = Homography(a: 1, b: 2, c: 3, d: 2, e: 4, f: 6, g: 0, h: 0)
        XCTAssertNil(singular.inverted())
    }
}

final class BoardGeometryTests: XCTestCase {

    func testBoardCornersMapToImageCorners() throws {
        let quad = BoardQuad(
            topLeft: Vec2(100, 120),
            topRight: Vec2(980, 100),
            bottomRight: Vec2(1000, 990),
            bottomLeft: Vec2(80, 1000)
        )
        let geometry = try XCTUnwrap(BoardGeometry(quad: quad))

        let corners: [(Vec2, Vec2)] = [
            (Vec2(0, 0), quad.topLeft),
            (Vec2(1000, 0), quad.topRight),
            (Vec2(1000, 1000), quad.bottomRight),
            (Vec2(0, 1000), quad.bottomLeft)
        ]
        for (boardPoint, expected) in corners {
            let mapped = geometry.imagePoint(fromBoard: boardPoint)
            XCTAssertEqual(mapped.x, expected.x, accuracy: 1e-6)
            XCTAssertEqual(mapped.y, expected.y, accuracy: 1e-6)

            let back = geometry.boardPoint(fromImage: expected)
            XCTAssertEqual(back.x, boardPoint.x, accuracy: 1e-6)
            XCTAssertEqual(back.y, boardPoint.y, accuracy: 1e-6)
        }
    }

    func testBoardImageRoundTripForInteriorPoints() throws {
        let quad = BoardQuad(
            topLeft: Vec2(40, 260),
            topRight: Vec2(1040, 280),
            bottomRight: Vec2(1060, 1280),
            bottomLeft: Vec2(20, 1260)
        )
        let geometry = try XCTUnwrap(BoardGeometry(quad: quad))
        let samples = [Vec2(500, 500), Vec2(123, 878), Vec2(910, 60), Vec2(740, 640)]
        for sample in samples {
            let roundTripped = geometry.boardPoint(fromImage: geometry.imagePoint(fromBoard: sample))
            XCTAssertEqual(roundTripped.x, sample.x, accuracy: 1e-6)
            XCTAssertEqual(roundTripped.y, sample.y, accuracy: 1e-6)
        }
    }

    func testBoardRadiusConvertsUsingLocalScale() throws {
        // A board mapped to an 800×800 pixel region at 1:1.25 scale.
        let quad = BoardQuad(
            topLeft: Vec2(100, 100),
            topRight: Vec2(900, 100),
            bottomRight: Vec2(900, 900),
            bottomLeft: Vec2(100, 900)
        )
        let geometry = try XCTUnwrap(BoardGeometry(quad: quad))
        // 20 image pixels = 25 board units when 1000 board units span 800 pixels.
        let boardRadius = geometry.boardRadius(atImage: Vec2(500, 500), imageRadius: 20)
        XCTAssertEqual(boardRadius, 25, accuracy: 1e-6)
        XCTAssertEqual(geometry.pixelsPerBoardUnit, 0.8, accuracy: 1e-9)
    }

    func testInvalidQuadsAreRejected() {
        // Bow-tie (self-intersecting) ordering is not convex.
        let bowTie = BoardQuad(
            topLeft: Vec2(0, 0),
            topRight: Vec2(100, 100),
            bottomRight: Vec2(100, 0),
            bottomLeft: Vec2(0, 100)
        )
        XCTAssertFalse(bowTie.isConvex)
        XCTAssertNil(BoardGeometry(quad: bowTie))

        // Degenerate collapsed quad.
        let collapsed = BoardQuad(topLeft: .zero, topRight: .zero, bottomRight: .zero, bottomLeft: .zero)
        XCTAssertNil(BoardGeometry(quad: collapsed))
    }

    func testOrderedQuadFromShuffledCorners() throws {
        let topLeft = Vec2(100, 100)
        let topRight = Vec2(900, 120)
        let bottomRight = Vec2(880, 900)
        let bottomLeft = Vec2(120, 880)
        let shuffled = [bottomRight, topLeft, bottomLeft, topRight]
        let quad = try XCTUnwrap(BoardQuad.ordered(from: shuffled))
        XCTAssertEqual(quad.topLeft, topLeft)
        XCTAssertEqual(quad.topRight, topRight)
        XCTAssertEqual(quad.bottomRight, bottomRight)
        XCTAssertEqual(quad.bottomLeft, bottomLeft)
        XCTAssertGreaterThan(quad.signedArea, 0)
    }

    func testDefaultQuadIsCentredSquare() {
        let quad = BoardQuad.defaultQuad(imageSize: Vec2(1000, 2000), coverage: 0.8)
        XCTAssertEqual(quad.shortestEdge, 800, accuracy: 1e-9)
        XCTAssertEqual(quad.center.x, 500, accuracy: 1e-9)
        XCTAssertEqual(quad.center.y, 1000, accuracy: 1e-9)
        // Normalising then scaling back restores the original corners.
        let restored = quad.normalized(in: Vec2(1000, 2000)).scaled(to: Vec2(1000, 2000))
        XCTAssertEqual(restored.meanCornerDistance(to: quad), 0, accuracy: 1e-9)
    }

    func testMeanCornerDistance() {
        let a = BoardQuad(topLeft: Vec2(0, 0), topRight: Vec2(10, 0), bottomRight: Vec2(10, 10), bottomLeft: Vec2(0, 10))
        let b = BoardQuad(topLeft: Vec2(3, 4), topRight: Vec2(10, 0), bottomRight: Vec2(10, 10), bottomLeft: Vec2(0, 10))
        XCTAssertEqual(a.meanCornerDistance(to: b), 1.25, accuracy: 1e-9)
    }
}
