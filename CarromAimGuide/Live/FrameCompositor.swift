import UIKit
import CoreImage
import CoreVideo
import CoreMedia
import CarromEngine

/// Renders an annotated live frame: the captured image plus the same guide overlay used in the Aim
/// Assistant, an auto-coach caption, and a pixel buffer ready for the Picture-in-Picture layer.
///
/// One instance is owned by the live pipeline and used serially from its processing queue.
final class FrameCompositor {

    struct Output {
        /// Annotated frame for the in-app monitor and the PiP display layer.
        let image: UIImage
        /// BGRA pixel buffer containing the same frame, ready for `PiPManager` (only created when requested).
        let pixelBuffer: CVPixelBuffer?
        let pixelSize: CGSize
    }

    /// Longest side of the composited output, in pixels. Keeps live Camera/PiP smooth and low-latency.
    static let maxOutputDimension: CGFloat = 640

    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private var pool: CVPixelBufferPool?
    private var poolSize = CGSize.zero

    // MARK: - Public API

    /// Composites a guide overlay onto the captured frame and converts the result to a pixel buffer.
    /// Returns `nil` if the frame cannot be rendered (for example, an unexpected pixel format).
    func composite(
        frame pixelBuffer: CVPixelBuffer,
        analysis: LiveAnalysisResult,
        settings: AimSettings,
        includePixelBuffer: Bool = true
    ) -> Output? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = ciImage.extent
        guard extent.width > 8, extent.height > 8, !extent.isInfinite else { return nil }

        let minScale: CGFloat = 1.0
        let scale = min(minScale, Self.maxOutputDimension / max(extent.width, extent.height))
        let minOut: Int = 2
        let outWidth = max(minOut, Int((extent.width * scale).rounded()))
        let outHeight = max(minOut, Int((extent.height * scale).rounded()))
        let outSize = CGSize(width: CGFloat(outWidth), height: CGFloat(outHeight))

        let normalised = ciImage
            .transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(outWidth) / extent.width, y: CGFloat(outHeight) / extent.height))
        guard let baseCG = ciContext.createCGImage(normalised, from: CGRect(origin: .zero, size: outSize)) else { return nil }

        // Pixels per "display point": the PiP window is roughly 360 points across, so scaling
        // strokes by this factor keeps the guide legible at any capture resolution.
        let minUnit: CGFloat = 1
        let maxDimension: CGFloat = 380.0
        let unit = max(minUnit, max(CGFloat(outWidth), CGFloat(outHeight)) / maxDimension)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: outSize, format: format)
        let image = renderer.image { context in
            let cg = context.cgContext
            cg.interpolationQuality = .medium
            UIImage(cgImage: baseCG).draw(in: CGRect(origin: .zero, size: outSize))
            drawGuide(in: cg, size: outSize, analysis: analysis, settings: settings, unit: unit)
            drawBanner(in: cg, size: outSize, analysis: analysis, unit: unit)
        }

        // Skip the extra CVPixelBuffer copy for Camera Assist (only PiP Screen Assist needs it).
        var outBuffer: CVPixelBuffer?
        if includePixelBuffer,
           let outCG = image.cgImage,
           let buffer = makePixelBuffer(width: outWidth, height: outHeight) {
            let outputRect = CGRect(x: 0, y: 0, width: CGFloat(outWidth), height: CGFloat(outHeight))
            ciContext.render(CIImage(cgImage: outCG), to: buffer, bounds: outputRect, colorSpace: colorSpace)
            outBuffer = buffer
        }
        return Output(image: image, pixelBuffer: outBuffer, pixelSize: outSize)
    }

    // MARK: - Guide overlay

    private func drawGuide(in cg: CGContext, size: CGSize, analysis: LiveAnalysisResult, settings: AimSettings, unit: CGFloat) {
        guard let quadNormalized = analysis.quadNormalized else { return }
        let sizeVec = Vec2(Double(size.width), Double(size.height))
        let quad = quadNormalized.scaled(to: sizeVec)

        // Corner brackets so the user can see that the board is locked.
        drawCornerBrackets(in: cg, corners: quad.points.map { CGPoint(x: $0.x, y: $0.y) }, size: size, unit: unit)

        guard let geometry = BoardGeometry(quad: quad), let striker = analysis.striker, !analysis.coins.isEmpty else {
            return
        }

        let pockets = settings.pockets
        let primary = analysis.primary
        let aimAngle = primary?.aimAngle ?? -Double.pi / 2
        let solution: ShotSolution?
        if let primary {
            solution = TrajectoryEngine.compute(
                ShotRequest(
                    striker: striker,
                    coins: analysis.coins,
                    pockets: pockets,
                    targetCoinID: primary.coinID,
                    aimAngle: primary.aimAngle,
                    guideLength: settings.guideLength,
                    maxRebounds: settings.effectiveReboundCount,
                    predictsCollisions: true
                )
            )
        } else {
            solution = nil
        }

        let input = GuideInput(
            geometry: geometry,
            striker: striker,
            coins: analysis.coins,
            targetCoinID: primary?.coinID,
            selectedPocketIndex: primary?.pocketIndex,
            aimAngle: aimAngle,
            solution: solution,
            settings: settings,
            isAlignmentLocked: primary != nil
        )
        let plan = AimGuideBuilder.build(input, unit: unit)
        CGPlanPainter.draw(plan, settings: settings, in: cg, scale: 1)
    }

    private func drawCornerBrackets(in cg: CGContext, corners: [CGPoint], size: CGSize, unit: CGFloat) {
        guard corners.count == 4 else { return }
        let bracketLength: CGFloat = 26
        let length = bracketLength * unit
        let strokeWidth: CGFloat = 2.2
        let color = UIColor(hex: 0xC6FF3D, alpha: 0.85)
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(strokeWidth * unit)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        for (index, corner) in corners.enumerated() {
            // Point each bracket arm toward its two neighbouring corners.
            let prev = corners[(index + 3) % 4]
            let next = corners[(index + 1) % 4]
            for neighbour in [prev, next] {
                let dx = neighbour.x - corner.x
                let dy = neighbour.y - corner.y
                let minLength: CGFloat = 1
                let lengthOfEdge = max(minLength, hypot(dx, dy))
                let quarter: CGFloat = 0.3
                let arm = min(length, lengthOfEdge * quarter)
                let tip = CGPoint(x: corner.x + dx / lengthOfEdge * arm, y: corner.y + dy / lengthOfEdge * arm)
                cg.move(to: corner)
                cg.addLine(to: tip)
            }
        }
        cg.strokePath()
        cg.restoreGState()
        _ = size
    }

    // MARK: - Auto-coach banner

    private func drawBanner(in cg: CGContext, size: CGSize, analysis: LiveAnalysisResult, unit: CGFloat) {
        let text: String
        let tint: UIColor
        if let primary = analysis.primary {
            text = String(format: "%@ → %@ · %.1f° cut", primary.targetKind.displayName, primary.pocketName, primary.cutAngleDegrees)
            tint = UIColor(hex: 0xC6FF3D)
        } else if analysis.quadNormalized == nil {
            text = "Line up the full board"
            tint = UIColor.white
        } else if analysis.striker == nil {
            text = "Striker not detected"
            tint = UIColor(hex: 0xFFC857)
        } else if analysis.coins.isEmpty {
            text = "No coins detected"
            tint = UIColor(hex: 0xFFC857)
        } else {
            text = "No direct pot from here"
            tint = UIColor(hex: 0xFFC857)
        }

        let base: CGFloat = unit
        let fontSize = 13.5 * base
        let font = UIFont.systemFont(ofSize: fontSize, weight: .heavy)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: tint,
            .paragraphStyle: paragraph
        ]
        let string = text as NSString
        let textSize = string.size(withAttributes: attributes)

        let twelve: CGFloat = 12
        let thirteen: CGFloat = 13
        let twentySix: CGFloat = 26
        let ten: CGFloat = 10
        let twenty: CGFloat = 20
        let ninePointFive: CGFloat = 9.5
        let onePoint4: CGFloat = 1.4
        let twoPoint2: CGFloat = 2.2
        let margin = twelve * base
        let bannerHeight = textSize.height + thirteen * base
        let bannerWidth = min(size.width - margin * 2, textSize.width + twentySix * base)
        let bannerRect = CGRect(
            x: (size.width - bannerWidth) / 2,
            y: ten * base,
            width: bannerWidth,
            height: bannerHeight
        )

        // Backplate.
        let path = UIBezierPath(roundedRect: bannerRect, cornerRadius: bannerHeight / 2)
        cg.saveGState()
        cg.setFillColor(UIColor.black.withAlphaComponent(0.74).cgColor)
        cg.addPath(path.cgPath)
        cg.fillPath()
        cg.setStrokeColor(tint.withAlphaComponent(0.55).cgColor)
        cg.setLineWidth(onePoint4 * base)
        cg.addPath(path.cgPath)
        cg.strokePath()
        cg.restoreGState()

        // Headline.
        let textRect = CGRect(
            x: bannerRect.minX + ten * base,
            y: bannerRect.midY - textSize.height / 2,
            width: bannerRect.width - twenty * base,
            height: textSize.height
        )
        string.draw(in: textRect, withAttributes: attributes)

        // Small "AUTO-COACH" tag in the bottom-left corner, plus a not-affiliated note.
        let tagAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: ninePointFive * base, weight: .bold),
            .foregroundColor: UIColor.white.withAlphaComponent(0.62)
        ]
        ("AUTO-COACH · NOT AFFILIATED WITH CARROM POOL" as NSString).draw(
            at: CGPoint(x: margin, y: size.height - ninePointFive * base - twelve * base),
            withAttributes: tagAttributes
        )
    }

    // MARK: - Pixel buffer pool

    private func makePixelBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        let size = CGSize(width: CGFloat(width), height: CGFloat(height))
        if pool == nil || poolSize != size {
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                kCVPixelBufferMetalCompatibilityKey as String: true
            ]
            var newPool: CVPixelBufferPool?
            let status = CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &newPool)
            guard status == kCVReturnSuccess, let newPool else { return nil }
            pool = newPool
            poolSize = size
        }
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
        guard status == kCVReturnSuccess else { return nil }
        return buffer
    }
}
