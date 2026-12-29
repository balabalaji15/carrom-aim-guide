import UIKit
import CoreImage
import CarromEngine

/// Rectifies the calibrated board quadrilateral into a square, top-down board image.
///
/// The rectified image makes the Aim Assistant far easier to use on full-screen phone
/// screenshots: the playing surface fills the canvas instead of a small slanted patch.
/// The canonical board space maps 1:1 onto the rectified image's bounds.
enum BoardRectifier {
    static let outputSide: CGFloat = 1000

    private static let context: CIContext = CIContext(options: [.cacheIntermediates: false])

    /// Returns a square, perspective-corrected board image, or `nil` if rectification fails.
    static func rectify(image: UIImage, quad: BoardQuad) -> UIImage? {
        guard let cgImage = image.cgImage, quad.isFinite, quad.isConvex else { return nil }
        let pixelWidth = CGFloat(cgImage.width)
        let pixelHeight = CGFloat(cgImage.height)
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }

        // Reject degenerate quads before handing them to Core Image.
        let minEdge = quad.shortestEdge
        guard minEdge > max(pixelWidth, pixelHeight) * 0.08 else { return nil }

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        let input = CIImage(cgImage: cgImage)

        // Core Image uses a bottom-left origin, so flip Y for each corner.
        func vector(_ point: Vec2) -> CIVector {
            let x = GeometryMath.clamp(point.x, 0, Double(pixelWidth))
            let y = GeometryMath.clamp(Double(pixelHeight) - point.y, 0, Double(pixelHeight))
            return CIVector(x: CGFloat(x), y: CGFloat(y))
        }

        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(vector(quad.topLeft), forKey: "inputTopLeft")
        filter.setValue(vector(quad.topRight), forKey: "inputTopRight")
        filter.setValue(vector(quad.bottomRight), forKey: "inputBottomRight")
        filter.setValue(vector(quad.bottomLeft), forKey: "inputBottomLeft")

        guard let output = filter.outputImage else { return nil }
        let extent = output.extent
        guard !extent.isNull, !extent.isInfinite, !extent.isEmpty else { return nil }
        let integral = extent.integral
        guard integral.width >= 16, integral.height >= 16, integral.width <= 12_000, integral.height <= 12_000 else { return nil }

        guard let rectifiedCG = context.createCGImage(output, from: integral) else { return nil }
        let rectified = UIImage(cgImage: rectifiedCG)

        // Resample into a fixed square so overlays and hit-testing are crisp and predictable.
        let side = outputSide
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            rectified.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
    }
}
