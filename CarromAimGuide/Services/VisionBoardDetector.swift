import UIKit
import Vision
import CarromEngine

/// Finds the carrom playing surface in a screenshot using Vision.
///
/// Strategy: try `VNDetectDocumentSegmentationRequest` first (it handles large, slightly skewed
/// quadrilaterals well), then fall back to `VNDetectRectanglesRequest`. Any candidate must pass
/// geometric sanity checks (reasonable area, roughly square after perspective, convex, finite).
enum VisionBoardDetector {

    static func detect(in image: UIImage) -> BoardDetectionResult {
        guard let cgImage = image.cgImage else { return .none }
        let imageSize = Vec2(Double(cgImage.width), Double(cgImage.height))
        guard imageSize.x > 32, imageSize.y > 32 else { return .none }

        // 1. Document segmentation.
        let documentRequest = VNDetectDocumentSegmentationRequest()
        let documentHandler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try documentHandler.perform([documentRequest])
            if let observation = documentRequest.results?.first,
               let quad = makeQuad(from: observation, imageSize: imageSize),
               isPlausible(quad, imageSize: imageSize) {
                return BoardDetectionResult(quad: quad, source: "Vision document outline", confidence: Double(observation.confidence))
            }
        } catch {
            // Fall through to rectangle detection.
        }

        // 2. Rectangle detection.
        let rectangleRequest = VNDetectRectanglesRequest()
        rectangleRequest.minimumAspectRatio = 0.62
        rectangleRequest.maximumAspectRatio = 1.6
        rectangleRequest.quadratureTolerance = 35
        rectangleRequest.minimumSize = 0.3
        rectangleRequest.minimumConfidence = 0.5
        rectangleRequest.maximumObservations = 8

        let rectangleHandler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try rectangleHandler.perform([rectangleRequest])
        } catch {
            return .none
        }

        var best: (quad: BoardQuad, score: Double)?
        for observation in rectangleRequest.results ?? [] {
            guard let quad = makeQuad(from: observation, imageSize: imageSize),
                  isPlausible(quad, imageSize: imageSize) else { continue }
            let areaFraction = quad.area / (imageSize.x * imageSize.y)
            let minEdge: Double = 1
        let squareness = quad.shortestEdge / max(quad.longestEdge, minEdge)
            let score = Double(observation.confidence) * 0.5 + areaFraction * 0.35 + squareness * 0.15
            if best == nil || score > best!.score {
                best = (quad, score)
            }
        }

        if let best {
            let minScore: Double = 0
        let maxScore: Double = 1
        let confidence = min(maxScore, max(minScore, best.score))
        return BoardDetectionResult(quad: best.quad, source: "Vision rectangle outline", confidence: confidence)
        }
        return .none
    }

    // MARK: - Observation conversion

    /// Converts a Vision rectangle observation (normalised, origin bottom-left) into a clockwise
    /// pixel-space `BoardQuad` (origin top-left, Y down).
    static func makeQuad(from observation: VNRectangleObservation, imageSize: Vec2) -> BoardQuad? {
        func toPixel(_ point: CGPoint) -> Vec2 {
            Vec2(Double(point.x) * imageSize.x, (1.0 - Double(point.y)) * imageSize.y)
        }
        let corners = [
            toPixel(observation.topLeft),
            toPixel(observation.topRight),
            toPixel(observation.bottomRight),
            toPixel(observation.bottomLeft)
        ]
        return BoardQuad.ordered(from: corners)
    }

    /// Rejects candidates that cannot be a carrom playing surface.
    static func isPlausible(_ quad: BoardQuad, imageSize: Vec2) -> Bool {
        guard quad.isFinite, quad.isConvex else { return false }
        let imageArea = imageSize.x * imageSize.y
        guard imageArea > 0 else { return false }
        let areaFraction = quad.area / imageArea
        guard areaFraction >= 0.05, areaFraction <= 1.02 else { return false }
        let ratio = quad.shortestEdge / max(quad.longestEdge, 1e-9)
        guard ratio >= 0.55, ratio <= 1.0 else { return false }
        // All corners must sit on (or very near) the image.
        let toleranceX = imageSize.x * 0.04
        let toleranceY = imageSize.y * 0.04
        let inBounds = quad.points.allSatisfy { point in
            point.x >= -toleranceX && point.x <= imageSize.x + toleranceX &&
            point.y >= -toleranceY && point.y <= imageSize.y + toleranceY
        }
        return inBounds
    }
}
