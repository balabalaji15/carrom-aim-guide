import XCTest
import CarromEngine

final class BoardLayoutsTests: XCTestCase {

    func testStandardLayoutCountsAndPositions() {
        let pieces = BoardLayouts.standard()
        XCTAssertEqual(pieces.count, 20)

        let whites = pieces.filter { $0.kind == .white }
        let blacks = pieces.filter { $0.kind == .black }
        let queens = pieces.filter { $0.kind == .queen }
        let strikers = pieces.filter { $0.kind == .striker }
        XCTAssertEqual(whites.count, 9)
        XCTAssertEqual(blacks.count, 9)
        XCTAssertEqual(queens.count, 1)
        XCTAssertEqual(strikers.count, 1)

        XCTAssertEqual(queens[0].position.x, 500, accuracy: 1e-9)
        XCTAssertEqual(queens[0].position.y, 500, accuracy: 1e-9)
        XCTAssertEqual(strikers[0].position.x, 500, accuracy: 1e-9)
        XCTAssertEqual(strikers[0].position.y, BoardMetrics.baselineY, accuracy: 1e-9)
        XCTAssertEqual(Set(pieces.map(\.id)).count, 20, "Every piece needs a unique id")
    }

    func testStandardLayoutPiecesDoNotOverlapAndStayInBounds() {
        for (coinRadius, strikerRadius) in [(22.0, 30.0), (24.0, 33.0), (30.0, 42.0)] {
            let pieces = BoardLayouts.standard(coinRadius: coinRadius, strikerRadius: strikerRadius)
            for (index, piece) in pieces.enumerated() {
                XCTAssertGreaterThanOrEqual(piece.position.x - piece.radius, -1e-9)
                XCTAssertLessThanOrEqual(piece.position.x + piece.radius, BoardMetrics.size + 1e-9)
                XCTAssertGreaterThanOrEqual(piece.position.y - piece.radius, -1e-9)
                XCTAssertLessThanOrEqual(piece.position.y + piece.radius, BoardMetrics.size + 1e-9)

                for other in pieces[(index + 1)...] {
                    XCTAssertGreaterThanOrEqual(
                        piece.position.distance(to: other.position),
                        piece.radius + other.radius - 1e-6,
                        "Pieces \(piece.kind) and \(other.kind) overlap for radii \(coinRadius)/\(strikerRadius)"
                    )
                }
            }
        }
    }

    func testMakeCoinAvoidsOverlap() {
        let existing = BoardLayouts.standard()
        let created = BoardLayouts.makeCoin(kind: .white, near: Vec2(500, 500), existing: existing, radius: 24)
        XCTAssertEqual(created.kind, .white)
        for piece in existing {
            XCTAssertGreaterThanOrEqual(created.position.distance(to: piece.position), created.radius + piece.radius - 1e-9)
        }
    }

    func testMakeCoinClampsToBoard() {
        let created = BoardLayouts.makeCoin(kind: .black, near: Vec2(-50, 2000), existing: [], radius: 24)
        XCTAssertEqual(created.position.x, 24, accuracy: 1e-9)
        XCTAssertEqual(created.position.y, 976, accuracy: 1e-9)
    }
}
