import CoreGraphics
import CarromEngine

/// Aspect-fit layout of a source image inside a container, plus coordinate conversions between
/// view points and image pixels.
struct ImageLayout {
    let imageSize: CGSize
    let imageRect: CGRect

    init(imageSize: CGSize, in bounds: CGSize) {
        self.imageSize = imageSize
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            self.imageRect = .zero
            return
        }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let fitted = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        self.imageRect = CGRect(
            x: (bounds.width - fitted.width) / 2,
            y: (bounds.height - fitted.height) / 2,
            width: fitted.width,
            height: fitted.height
        )
    }

    var isDegenerate: Bool { imageRect.width <= 0.5 || imageRect.height <= 0.5 }

    /// View points per source-image pixel.
    var viewScale: CGFloat {
        guard imageSize.width > 0 else { return 1 }
        return imageRect.width / imageSize.width
    }

    /// Converts an image-pixel position (origin top-left) into view points.
    func viewPoint(_ point: Vec2) -> CGPoint {
        let scale = viewScale
        return CGPoint(
            x: imageRect.minX + CGFloat(point.x) * scale,
            y: imageRect.minY + CGFloat(point.y) * scale
        )
    }

    /// Converts a view point into an image-pixel position.
    func imagePoint(_ point: CGPoint) -> Vec2 {
        let scale = viewScale
        guard scale > 0 else { return .zero }
        return Vec2(
            Double((point.x - imageRect.minX) / scale),
            Double((point.y - imageRect.minY) / scale)
        )
    }
}
