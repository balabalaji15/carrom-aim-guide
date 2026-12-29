import UIKit
import CoreGraphics
import CarromEngine

/// Image helpers shared by import, detection, calibration and rendering.
enum ImageUtilities {

    /// Returns a redrawn, upright copy of `image`, downscaled so that neither side exceeds
    /// `maxDimension` pixels. The result always has `scale == 1`, so `size` equals pixel size.
    static func normalized(_ image: UIImage, maxDimension: CGFloat = 1600) -> UIImage {
        let sourceSize = image.size
        guard sourceSize.width > 0, sourceSize.height > 0 else { return image }

        let longest = max(sourceSize.width, sourceSize.height)
        var ratio: CGFloat = 1
        if longest > maxDimension { ratio = maxDimension / longest }
        let minTarget: CGFloat = 1
        let target = CGSize(
            width: max(minTarget, (sourceSize.width * ratio).rounded()),
            height: max(minTarget, (sourceSize.height * ratio).rounded())
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: target))
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// Pixel size of a normalised image.
    static func pixelSize(of image: UIImage) -> CGSize {
        if let cg = image.cgImage {
            return CGSize(width: CGFloat(cg.width), height: CGFloat(cg.height))
        }
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    /// Loads image data into a `UIImage` and normalises it. Returns `nil` for undecodable data.
    static func decode(_ data: Data, maxDimension: CGFloat = 1600) -> UIImage? {
        guard let image = UIImage(data: data), image.size.width > 0 else { return nil }
        return normalized(image, maxDimension: maxDimension)
    }
}

/// A CPU-side RGBA8 copy of an image used for colour sampling during piece classification.
final class RGBABitmap {
    let width: Int
    let height: Int
    private var pixels: [UInt8]

    init?(cgImage: CGImage) {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0, w * h <= 12_000_000 else { return nil }
        width = w
        height = h
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let drawn: Bool = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let context = CGContext(
                    data: base,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else { return false }
            context.interpolationQuality = .none
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        pixels = buffer
    }

    /// Average colour of the disc centred at (`centerX`, `centerY`) with the given radius (pixels, Y down).
    /// `innerFraction` limits sampling to the central part of the disc so rims and rings are ignored.
    func averageColor(centerX: CGFloat, centerY: CGFloat, radius: CGFloat, innerFraction: CGFloat = 0.55) -> (r: Double, g: Double, b: Double, a: Double)? {
        let minSampleRadius: CGFloat = 1.0
        let sampleRadius = max(minSampleRadius, radius * innerFraction)
        let steps = 9
        var rSum = 0.0, gSum = 0.0, bSum = 0.0, aSum = 0.0
        var count = 0.0

        for row in 0..<steps {
            for column in 0..<steps {
                let fx = (CGFloat(column) + 0.5) / CGFloat(steps) * 2 - 1
                let fy = (CGFloat(row) + 0.5) / CGFloat(steps) * 2 - 1
                guard fx * fx + fy * fy <= 1.0 else { continue }
                let x = Int((centerX + fx * sampleRadius).rounded())
                let y = Int((centerY + fy * sampleRadius).rounded())
                guard x >= 0, y >= 0, x < width, y < height else { continue }
                let offset = (y * width + x) * 4
                let alpha = Double(pixels[offset + 3]) / 255.0
                guard alpha > 0.05 else { continue }
                // Un-premultiply so translucent PNG pixels report true colour.
                rSum += Double(pixels[offset]) / alpha
                gSum += Double(pixels[offset + 1]) / alpha
                bSum += Double(pixels[offset + 2]) / alpha
                aSum += alpha
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return (rSum / count, gSum / count, bSum / count, aSum / count)
    }
}

/// Normalises images and converts between common representations.
extension UIImage {
    /// Upright, downscaled copy ready for analysis.
    func analysisCopy(maxDimension: CGFloat = 1600) -> UIImage {
        ImageUtilities.normalized(self, maxDimension: maxDimension)
    }
}
