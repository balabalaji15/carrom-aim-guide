import UIKit
import Vision
import CarromEngine

/// Locates coins and the striker inside a calibrated board using Vision contours plus colour
/// sampling. Results are candidates: the user can always add, move, relabel or delete pieces.
enum VisionPieceDetector {

    /// Radius (board units) above which a detected disc is treated as the striker.
    static let strikerRadiusThreshold: Double = 28.5

    private struct Candidate {
        var piece: CarromPiece
        var score: Double
    }

    static func detect(in image: UIImage, geometry: BoardGeometry, pockets: [Pocket]) -> [CarromPiece] {
        guard let cgImage = image.cgImage else { return [] }
        let imageWidth = Double(cgImage.width)
        let imageHeight = Double(cgImage.height)
        guard imageWidth > 32, imageHeight > 32 else { return [] }

        let request = VNDetectContoursRequest()
        request.contrastAdjustment = 1.6
        request.detectsDarkOnLight = false
        request.maximumImageDimension = 1600

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        guard let observation = request.results?.first else { return [] }

        let bitmap = RGBABitmap(cgImage: cgImage)
        let pocketModels = pockets.isEmpty ? Pocket.all() : pockets
        let imageSize = Vec2(imageWidth, imageHeight)

        var candidates: [Candidate] = []

        for contour in observation.topLevelContours {
            let normalized = contour.normalizedPoints
            guard normalized.count >= 8 else { continue }

            // Vision uses a bottom-left origin; convert to pixel coordinates with Y down.
            var points: [Vec2] = []
            points.reserveCapacity(normalized.count)
            var minX = Double.infinity
            var minY = Double.infinity
            var maxX = -Double.infinity
            var maxY = -Double.infinity
            for raw in normalized {
                let x = Double(raw.x) * imageWidth
                let y = (1.0 - Double(raw.y)) * imageHeight
                guard x.isFinite, y.isFinite else { continue }
                points.append(Vec2(x, y))
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
            guard points.count >= 8 else { continue }

            let width = maxX - minX
            let height = maxY - minY
            guard width > 3, height > 3 else { continue }

            // Discs stay roughly circular even under mild perspective.
            let aspect = width / height
            guard aspect >= 0.62, aspect <= 1.6 else { continue }

            let centerPixel = Vec2((minX + maxX) / 2.0, (minY + maxY) / 2.0)
            let boundingRadius = (width + height) / 4.0

            // Containment: the whole candidate must sit inside the playing surface.
            let centerBoard = geometry.boardPoint(fromImage: centerPixel)
            guard centerBoard.isFinite,
                  centerBoard.x >= 0, centerBoard.x <= geometry.size,
                  centerBoard.y >= 0, centerBoard.y <= geometry.size else { continue }
            // A disc touching the cushions has its bounding box clipped, so allow a small margin.
            let edgeMargin = 2.0
            guard minX >= -edgeMargin, minY >= -edgeMargin,
                  maxX <= imageWidth + edgeMargin, maxY <= imageHeight + edgeMargin else { continue }

            let radiusBoard = geometry.boardRadius(atImage: centerPixel, imageRadius: boundingRadius)
            guard radiusBoard >= 15.0, radiusBoard <= 44.0 else { continue }

            // Pockets are dark corner circles; a piece never sits inside one.
            let nearPocket = pocketModels.contains { pocket in
                pocket.center.distance(to: centerBoard) < pocket.radius + radiusBoard * 0.75
            }
            if nearPocket { continue }

            // Circularity: polygon area compared with its bounding box (a disc fills π/4 ≈ 0.785).
            let polygonArea = abs(signedArea(of: points))
            let boxArea = width * height
            guard boxArea > 0 else { continue }
            let fillRatio = polygonArea / boxArea
            guard fillRatio >= 0.56, fillRatio <= 0.94 else { continue }
            let minCircularity: Double = 0
            let circularity = max(minCircularity, 1.0 - abs(fillRatio - Double.pi / 4.0) / 0.24)

            // The contour's bounding box can be larger than the visible disc when a piece carries
            // a ring or shadow. Colour is sampled from the interior so rims do not skew the result.
            let kind = classify(
                radiusBoard: radiusBoard,
                centerPixel: centerPixel,
                radiusPixel: boundingRadius,
                bitmap: bitmap
            )
            let radius = kind == .striker ? BoardMetrics.defaultStrikerRadius : BoardMetrics.defaultCoinRadius
            let score = circularity + (kind == .striker ? 0.15 : 0.0)

            let piece = CarromPiece(kind: kind, position: centerBoard, radius: radius)
            candidates.append(Candidate(piece: piece, score: score))
        }

        return selectPieces(from: candidates, boardSize: geometry.size)
    }

    // MARK: - Classification

    private static func classify(radiusBoard: Double, centerPixel: Vec2, radiusPixel: Double, bitmap: RGBABitmap?) -> PieceKind {
        if radiusBoard >= strikerRadiusThreshold { return .striker }
        guard let bitmap,
              let color = bitmap.averageColor(centerX: CGFloat(centerPixel.x), centerY: CGFloat(centerPixel.y), radius: CGFloat(radiusPixel), innerFraction: 0.5) else {
            return .white
        }
        let r = color.r, g = color.g, b = color.b
        let brightness = 0.299 * r + 0.587 * g + 0.114 * b
        let maxChannel = max(r, max(g, b))
        let minChannel = min(r, min(g, b))
        let saturation = maxChannel > 1 ? (maxChannel - minChannel) / maxChannel : 0

        // Queen: clearly reddish.
        if r > 70, r > g * 1.28, r > b * 1.28, (r - max(g, b)) > 26, saturation > 0.32 {
            return .queen
        }
        // Black coin: dark and fairly neutral.
        if brightness < 100, saturation < 0.45 {
            return .black
        }
        return .white
    }

    // MARK: - Selection

    /// De-duplicates overlapping candidates and keeps at most one striker and 19 coins.
    private static func selectPieces(from candidates: [Candidate], boardSize: Double) -> [CarromPiece] {
        // Strongest candidates first so duplicates resolve to the cleanest contour.
        let sorted = candidates.sorted { lhs, rhs in
            if abs(lhs.score - rhs.score) > 1e-9 { return lhs.score > rhs.score }
            if lhs.piece.radius != rhs.piece.radius { return lhs.piece.radius > rhs.piece.radius }
            if lhs.piece.position.y != rhs.piece.position.y { return lhs.piece.position.y < rhs.piece.position.y }
            return lhs.piece.position.x < rhs.piece.position.x
        }

        var accepted: [CarromPiece] = []
        var strikerAccepted = false
        var coinCount = 0

        for candidate in sorted {
            let piece = candidate.piece
            if piece.kind == .striker {
                if strikerAccepted { continue }
            } else if coinCount >= 19 {
                continue
            }

            // Skip duplicates sitting on top of an already accepted piece.
            let overlapsExisting = accepted.contains { existing in
                existing.position.distance(to: piece.position) < (existing.radius + piece.radius) * 0.62
            }
            if overlapsExisting { continue }

            // Accepted pieces share a uniform radius so the physics model stays consistent.
            var normalized = piece
            normalized.radius = piece.kind == .striker ? BoardMetrics.defaultStrikerRadius : BoardMetrics.defaultCoinRadius
            normalized.position = normalized.position.clamped(min: normalized.radius, max: boardSize - normalized.radius)

            accepted.append(normalized)
            if normalized.kind == .striker {
                strikerAccepted = true
            } else {
                coinCount += 1
            }
        }

        // Stable, readable order: coins top-to-bottom then the striker.
        let coins = accepted.filter { $0.kind != .striker }.sorted { lhs, rhs in
            if abs(lhs.position.y - rhs.position.y) > 1 { return lhs.position.y < rhs.position.y }
            return lhs.position.x < rhs.position.x
        }
        let strikers = accepted.filter { $0.kind == .striker }
        return coins + strikers
    }

    // MARK: - Geometry helpers

    private static func signedArea(of points: [Vec2]) -> Double {
        guard points.count >= 3 else { return 0 }
        var sum = 0.0
        for index in 0..<points.count {
            let current = points[index]
            let next = points[(index + 1) % points.count]
            sum += current.x * next.y - next.x * current.y
        }
        return sum / 2.0
    }
}
