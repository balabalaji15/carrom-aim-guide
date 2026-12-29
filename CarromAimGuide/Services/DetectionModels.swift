import Foundation
import CarromEngine

/// Result of board-outline detection on a single image.
struct BoardDetectionResult {
    /// Detected playing-surface corners in image pixels, or `nil` when nothing plausible was found.
    var quad: BoardQuad?
    /// Human-readable name of the detector that produced the result.
    var source: String
    /// Heuristic confidence in `0...1` (`0` when `quad == nil`).
    var confidence: Double

    static let none = BoardDetectionResult(quad: nil, source: "Auto-detect missed", confidence: 0)
}

/// Full analysis of an imported screenshot: board corners, pieces and user-facing warnings.
struct DetectionResult {
    var quad: BoardQuad?
    var boardSource: String
    var pieces: [CarromPiece]
    var warnings: [String]
}
