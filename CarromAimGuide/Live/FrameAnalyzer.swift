import UIKit
import CoreImage
import CoreVideo
import CarromEngine

/// The output of analysing one live frame: where the board is, which pieces were found and the
/// ranked pot suggestions for the current striker position.
struct LiveAnalysisResult {
    /// Playing-surface corners normalised to `0...1` within the frame (top-left origin).
    var quadNormalized: BoardQuad?
    var pieces: [CarromPiece]
    var striker: CarromPiece?
    var coins: [CarromPiece]
    var recommendations: [ShotRecommendation]
    var primary: ShotRecommendation?
    /// True when the board outline was found in this frame (false when reusing a previous outline
    /// or when nothing was found).
    var boardDetected: Bool
    /// Frame width / height.
    var aspect: Double
    /// Size in pixels of the image that was actually analysed.
    var analyzedSize: CGSize
    var summary: String

    static let empty = LiveAnalysisResult(
        quadNormalized: nil,
        pieces: [],
        striker: nil,
        coins: [],
        recommendations: [],
        primary: nil,
        boardDetected: false,
        aspect: 1,
        analyzedSize: .zero,
        summary: "Waiting for frames…"
    )
}

/// Runs the same Vision-based detection as screenshot import against live capture frames, then
/// asks `AutoCoach` for the best pot. Runs on the model's processing queue; never touches the UI.
enum FrameAnalyzer {

    /// Frames are downscaled so the long side is at most this many pixels before analysis.
    /// 640px keeps live Vision detection ~2.5× faster than 1024px with minimal accuracy loss.
    static let analysisMaxDimension: CGFloat = 640

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// Analyses a captured frame. `previous` supplies the last known board outline (so a single
    /// missed outline detection does not blank the overlay) and the previous top recommendation
    /// (so the auto-coach's hysteresis bonus prevents flicker between near-equal options).
    static func analyze(
        pixelBuffer: CVPixelBuffer,
        settings: AimSettings,
        previous: LiveAnalysisResult?,
        lockedQuadNormalized: BoardQuad? = nil
    ) -> LiveAnalysisResult {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = ciImage.extent
        guard extent.width > 16, extent.height > 16, extent.isInfinite == false else { return .empty }

        let aspect = Double(extent.width / extent.height)
        let minScale: CGFloat = 1.0
        let scale = min(minScale, analysisMaxDimension / max(extent.width, extent.height))
        let minTarget: CGFloat = 2.0
        let targetSize = CGSize(
            width: max(minTarget, (extent.width * scale).rounded()),
            height: max(minTarget, (extent.height * scale).rounded())
        )
        let normalised = ciImage
            .transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
            .transformed(by: CGAffineTransform(scaleX: targetSize.width / extent.width, y: targetSize.height / extent.height))
        let targetRect = CGRect(origin: .zero, size: targetSize)
        guard let cgImage = ciContext.createCGImage(normalised, from: targetRect) else {
            return LiveAnalysisResult(
                quadNormalized: nil, pieces: [], striker: nil, coins: [], recommendations: [], primary: nil,
                boardDetected: false, aspect: aspect, analyzedSize: targetSize, summary: "Frame could not be decoded."
            )
        }
        let image = UIImage(cgImage: cgImage)
        let imageSize = Vec2(Double(cgImage.width), Double(cgImage.height))

        // 1. Board outline: when locked, keep tracking strictly inside the locked board quad
        //    (skips expensive rectangle/document segmentation so live assist stays fast and stable).
        let freshQuad: BoardQuad?
        let usedLocked: Bool
        if let lockedQuadNormalized {
            freshQuad = nil
            usedLocked = true
        } else {
            freshQuad = VisionBoardDetector.detect(in: image).quad
            usedLocked = false
        }
        let quad = lockedQuadNormalized?.scaled(to: imageSize)
            ?? freshQuad
            ?? previous?.quadNormalized?.scaled(to: imageSize)

        guard let quad, let geometry = BoardGeometry(quad: quad) else {
            return LiveAnalysisResult(
                quadNormalized: nil, pieces: [], striker: nil, coins: [], recommendations: [], primary: nil,
                boardDetected: false, aspect: aspect, analyzedSize: targetSize,
                summary: "Board not found — frame the whole playing surface."
            )
        }

        // 2. Pieces inside the board outline.
        let pockets = settings.pockets
        let detectedPieces = VisionPieceDetector.detect(in: image, geometry: geometry, pockets: pockets)
        let coins = detectedPieces.filter { $0.kind != .striker }
        let striker = detectedPieces.first { $0.kind == .striker }

        // 3. Potted shots for the detected striker.
        var recommendations: [ShotRecommendation] = []
        if let striker, !coins.isEmpty {
            recommendations = AutoCoach.recommend(
                striker: striker,
                coins: coins,
                pockets: pockets,
                limit: 3,
                previousCoinID: previous?.primary?.coinID,
                previousPocketIndex: previous?.primary?.pocketIndex
            )
        }
        let primary = recommendations.first

        // 4. Human summary for the monitor and accessibility.
        let summary: String
        if striker == nil {
            summary = "Striker not detected — make sure it is clearly visible."
        } else if coins.isEmpty {
            summary = "No coins detected yet."
        } else if let primary {
            summary = String(format: "%@ → %@ · %.1f° cut", primary.targetKind.displayName, primary.pocketName, primary.cutAngleDegrees)
        } else {
            summary = "No direct pot from this position."
        }

        return LiveAnalysisResult(
            quadNormalized: quad.normalized(in: imageSize),
            pieces: detectedPieces,
            striker: striker,
            coins: coins,
            recommendations: recommendations,
            primary: primary,
            boardDetected: usedLocked || freshQuad != nil,
            aspect: aspect,
            analyzedSize: targetSize,
            summary: summary
        )
    }
}
