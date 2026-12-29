import UIKit
import CarromEngine

/// Orchestrates board detection and piece detection into a single `DetectionResult`.
enum DetectionService {

    /// Analyses a normalised screenshot. Always returns a usable result: when the board outline
    /// cannot be found, pieces are still detected inside a centred square fallback.
    static func detect(image: UIImage) -> DetectionResult {
        let size = ImageUtilities.pixelSize(of: image)
        let imageSize = Vec2(Double(size.width), Double(size.height))
        guard imageSize.x > 32, imageSize.y > 32 else {
            return DetectionResult(quad: nil, boardSource: "Invalid image", pieces: [], warnings: ["The image is too small to analyse."])
        }

        let board = VisionBoardDetector.detect(in: image)
        let fallbackQuad = BoardQuad.defaultQuad(imageSize: imageSize, coverage: 0.86)
        let workingQuad = board.quad ?? fallbackQuad

        guard let geometry = BoardGeometry(quad: workingQuad) else {
            return DetectionResult(
                quad: board.quad,
                boardSource: board.source,
                pieces: [],
                warnings: ["Could not build a board mapping from the detected outline. Adjust it in Board Calibration."]
            )
        }

        let pockets = Pocket.all()
        let detected = VisionPieceDetector.detect(in: image, geometry: geometry, pockets: pockets)

        let coins = detected.filter { $0.kind != .striker }
        let hasStriker = detected.contains { $0.kind == .striker }

        var warnings: [String] = []
        if board.quad == nil {
            warnings.append("Board outline not detected — using a centred square. Fine-tune it in Board Calibration.")
        }
        if coins.isEmpty {
            warnings.append("No coins were detected automatically. Add them in Edit pieces or try a cleaner screenshot.")
        } else if coins.count < 10 {
            warnings.append("Only \(coins.count) coin\(coins.count == 1 ? "" : "s") detected. Use Edit pieces to add any that were missed.")
        }
        if !coins.isEmpty && !hasStriker {
            warnings.append("Striker not detected — a striker was placed on the lower baseline for you to drag into place.")
        }

        // Pieces come back in a stable order; the session normalises striker placement afterwards.
        return DetectionResult(quad: board.quad, boardSource: board.source, pieces: detected, warnings: warnings)
    }

    /// Board-outline detection only (used when re-detecting from the calibration screen).
    static func detectBoard(in image: UIImage) -> BoardDetectionResult {
        VisionBoardDetector.detect(in: image)
    }
}
