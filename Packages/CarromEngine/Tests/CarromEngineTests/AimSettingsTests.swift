import XCTest
import CarromEngine

final class AimSettingsTests: XCTestCase {

    func testDefaults() {
        let settings = AimSettings.default
        XCTAssertEqual(settings.lineColorHex, "#C6FF3D")
        XCTAssertEqual(settings.lineWidth, 3.5, accuracy: 1e-12)
        XCTAssertEqual(settings.lineOpacity, 0.95, accuracy: 1e-12)
        XCTAssertEqual(settings.guideLength, 1000, accuracy: 1e-12)
        XCTAssertTrue(settings.showArrow)
        XCTAssertTrue(settings.showTrajectories)
        XCTAssertTrue(settings.showCollisionPrediction)
        XCTAssertTrue(settings.showReboundPrediction)
        XCTAssertEqual(settings.reboundCount, 1)
        XCTAssertTrue(settings.showLabels)
        XCTAssertEqual(settings.sensitivity, 1.0, accuracy: 1e-12)
        XCTAssertTrue(settings.alignmentAssistEnabled)
        XCTAssertEqual(settings.alignmentSnapDegrees, 5.0, accuracy: 1e-12)
        XCTAssertEqual(settings.pocketRadius, BoardMetrics.defaultPocketRadius, accuracy: 1e-12)
        XCTAssertEqual(settings.pocketInset, BoardMetrics.defaultPocketInset, accuracy: 1e-12)
        XCTAssertEqual(settings.pockets.count, 4)
        XCTAssertEqual(settings.effectiveReboundCount, 1)
    }

    func testPocketsFollowBoardModel() {
        var settings = AimSettings.default
        settings.pocketRadius = 55
        settings.pocketInset = 70
        let pockets = settings.pockets
        XCTAssertEqual(pockets.count, 4)
        XCTAssertEqual(pockets[0].center, Vec2(70, 70))
        XCTAssertEqual(pockets[0].radius, 55, accuracy: 1e-12)
        XCTAssertEqual(pockets[1].center, Vec2(930, 70))
        XCTAssertEqual(pockets[2].center, Vec2(930, 930))
        XCTAssertEqual(pockets[3].center, Vec2(70, 930))
        XCTAssertEqual(pockets.map(\.shortName), ["TL", "TR", "BR", "BL"])
    }

    func testSanitizedClampsOutOfRangeValues() {
        var settings = AimSettings.default
        settings.lineColorHex = "00ff88"
        settings.lineWidth = 99
        settings.lineOpacity = -3
        settings.guideLength = 99999
        settings.reboundCount = 12
        settings.sensitivity = 0.01
        settings.alignmentSnapDegrees = 99
        settings.pocketRadius = 500
        settings.pocketInset = 2

        let clean = settings.sanitized()
        XCTAssertEqual(clean.lineColorHex, "#00FF88")
        XCTAssertEqual(clean.lineWidth, 10, accuracy: 1e-12)
        XCTAssertEqual(clean.lineOpacity, 0.15, accuracy: 1e-12)
        XCTAssertEqual(clean.guideLength, 1500, accuracy: 1e-12)
        XCTAssertEqual(clean.reboundCount, 3)
        XCTAssertEqual(clean.sensitivity, 0.25, accuracy: 1e-12)
        XCTAssertEqual(clean.alignmentSnapDegrees, 12, accuracy: 1e-12)
        XCTAssertEqual(clean.pocketRadius, 80, accuracy: 1e-12)
        XCTAssertEqual(clean.pocketInset, 20, accuracy: 1e-12)
    }

    func testInvalidColourFallsBackToDefault() {
        var settings = AimSettings.default
        settings.lineColorHex = "not-a-colour"
        XCTAssertEqual(settings.sanitized().lineColorHex, AimSettings.default.lineColorHex)
        XCTAssertNil(AimSettings.normalizedHex("#12345"))
        XCTAssertNil(AimSettings.normalizedHex("#GGGGGG"))
        XCTAssertEqual(AimSettings.normalizedHex("abcdef"), "#ABCDEF")
        XCTAssertEqual(AimSettings.normalizedHex(" #AbCdEf "), "#ABCDEF")
    }

    func testEffectiveReboundCountRespectsToggle() {
        var settings = AimSettings.default
        settings.reboundCount = 2
        XCTAssertEqual(settings.effectiveReboundCount, 2)
        settings.showReboundPrediction = false
        XCTAssertEqual(settings.effectiveReboundCount, 0)
    }

    func testCodableRoundTrip() throws {
        var settings = AimSettings.default
        settings.lineColorHex = "#5CE1E6"
        settings.lineWidth = 6.25
        settings.lineOpacity = 0.6
        settings.guideLength = 720
        settings.showArrow = false
        settings.showTrajectories = false
        settings.showCollisionPrediction = false
        settings.showReboundPrediction = true
        settings.reboundCount = 2
        settings.showLabels = false
        settings.sensitivity = 1.75
        settings.alignmentAssistEnabled = false
        settings.alignmentSnapDegrees = 8.5
        settings.pocketRadius = 51
        settings.pocketInset = 63

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AimSettings.self, from: data)
        XCTAssertEqual(decoded, settings)
    }

    func testDecodingPartialJSONUsesDefaults() throws {
        let json = Data(#"{"lineWidth": 6, "showArrow": false, "guideLength": 500}"#.utf8)
        let decoded = try JSONDecoder().decode(AimSettings.self, from: json)
        XCTAssertEqual(decoded.lineWidth, 6, accuracy: 1e-12)
        XCTAssertFalse(decoded.showArrow)
        XCTAssertEqual(decoded.guideLength, 500, accuracy: 1e-12)
        XCTAssertEqual(decoded.lineColorHex, AimSettings.default.lineColorHex)
        XCTAssertEqual(decoded.reboundCount, AimSettings.default.reboundCount)
        XCTAssertTrue(decoded.showReboundPrediction)
        XCTAssertTrue(decoded.alignmentAssistEnabled)
        XCTAssertEqual(decoded.alignmentSnapDegrees, AimSettings.default.alignmentSnapDegrees, accuracy: 1e-12)
    }

    func testDecodingClampsUnsafeStoredValues() throws {
        let json = Data(#"{"lineWidth": 500, "reboundCount": -9, "pocketInset": 900}"#.utf8)
        let decoded = try JSONDecoder().decode(AimSettings.self, from: json)
        XCTAssertEqual(decoded.lineWidth, 10, accuracy: 1e-12)
        XCTAssertEqual(decoded.reboundCount, 0)
        XCTAssertEqual(decoded.pocketInset, 110, accuracy: 1e-12)
    }
}
