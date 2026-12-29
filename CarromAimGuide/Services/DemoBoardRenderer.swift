import UIKit
import CarromEngine

/// Draws a synthetic, realistic-looking carrom board for the built-in demo.
///
/// The demo makes every screen explorable without importing a screenshot: the layout has a
/// clearly pottable white coin, a cluster around the queen and a striker on the lower baseline.
enum DemoBoardRenderer {

    static let canvasSide: CGFloat = 1200
    /// Pixel margin between the canvas edge and the playing surface.
    static let margin: CGFloat = 70
    /// Playing-surface size in pixels (canvasSide - 2 * margin).
    static let surfaceSide: CGFloat = canvasSide - margin * 2

    struct DemoBoard {
        let image: UIImage
        let quad: BoardQuad
        let pieces: [CarromPiece]
    }

    /// Demo layout in canonical board units. Kept small and readable so each piece is easy to see.
    static func demoPieces() -> [CarromPiece] {
        let coin = BoardMetrics.defaultCoinRadius
        let striker = BoardMetrics.defaultStrikerRadius
        var pieces: [CarromPiece] = []

        // Easy pot: white coin at (330, 420) with a clear lane to the top-left pocket.
        pieces.append(CarromPiece(kind: .white, position: Vec2(330, 420), radius: coin))

        // Queen cluster on the right-hand side of the board.
        let center = Vec2(680, 600)
        pieces.append(CarromPiece(kind: .queen, position: center, radius: coin))

        let inner = coin * 2 + 2.4
        let innerKinds: [PieceKind] = [.white, .black, .white, .black, .white, .black]
        for index in 0..<6 {
            let angle = Double(index) * (Double.pi / 3.0)
            let position = center + Vec2(cos(angle), sin(angle)) * inner
            pieces.append(CarromPiece(kind: innerKinds[index], position: position, radius: coin))
        }

        let outer = inner * 2
        let outerAngles: [Double] = [30, 90, 150, 270, 330]
        let outerKinds: [PieceKind] = [.black, .white, .black, .white, .black]
        for (index, degrees) in outerAngles.enumerated() {
            let angle = GeometryMath.radians(fromDegrees: degrees)
            let position = center + Vec2(cos(angle), sin(angle)) * outer
            pieces.append(CarromPiece(kind: outerKinds[index], position: position, radius: coin))
        }

        // A couple of loose coins for a natural look.
        pieces.append(CarromPiece(kind: .black, position: Vec2(820, 200), radius: coin))
        pieces.append(CarromPiece(kind: .white, position: Vec2(860, 780), radius: coin))
        pieces.append(CarromPiece(kind: .black, position: Vec2(150, 760), radius: coin))

        pieces.append(CarromPiece(kind: .striker, position: Vec2(500, 850), radius: striker))
        return pieces
    }

    static func makeDemoBoard(includePieces: Bool = true) -> DemoBoard {
        let pieces = demoPieces()
        let margin = Self.margin
        let surface = surfaceSide
        let scale = surface / CGFloat(BoardMetrics.size)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: canvasSide, height: canvasSide), format: format)
        let image = renderer.image { context in
            let cg = context.cgContext
            let full = CGRect(x: 0, y: 0, width: canvasSide, height: canvasSide)
            let colorSpace = CGColorSpaceCreateDeviceRGB()

            // Table backdrop.
            UIColor(hex: 0x0E1210).setFill()
            cg.fill(full)

            // Wooden frame.
            let frameRect = full.insetBy(dx: 18, dy: 18)
            let framePath = UIBezierPath(roundedRect: frameRect, cornerRadius: 34)
            cg.saveGState()
            framePath.addClip()
            let frameColors = [UIColor(hex: 0x4B2C16).cgColor, UIColor(hex: 0x2A170B).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: frameColors, locations: [0, 1]) {
                cg.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: canvasSide, y: canvasSide),
                    options: []
                )
            }
            cg.restoreGState()
            UIColor(hex: 0x8A5A2B, alpha: 0.55).setStroke()
            framePath.lineWidth = 3
            framePath.stroke()

            // Playing surface.
            let surfaceRect = CGRect(x: margin, y: margin, width: surface, height: surface)
            cg.saveGState()
            cg.addRect(surfaceRect)
            cg.clip()
            let surfaceColors = [UIColor(hex: 0xE3B36C).cgColor, UIColor(hex: 0xC48F4A).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: surfaceColors, locations: [0, 1]) {
                cg.drawRadialGradient(
                    gradient,
                    startCenter: CGPoint(x: canvasSide / 2, y: canvasSide / 2),
                    startRadius: 20,
                    endCenter: CGPoint(x: canvasSide / 2, y: canvasSide / 2),
                    endRadius: surface * 0.72,
                    options: [.drawsAfterEndLocation]
                )
            }
            // Subtle wood grain lines.
            UIColor(hex: 0x9C6B33, alpha: 0.16).setStroke()
            for offset in stride(from: 40.0, through: Double(surface), by: 74.0) {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: margin, y: margin + CGFloat(offset)))
                path.addLine(to: CGPoint(x: margin + surface, y: margin + CGFloat(offset)))
                path.lineWidth = 1.2
                path.stroke()
            }
            cg.restoreGState()

            func point(_ boardPoint: Vec2) -> CGPoint {
                CGPoint(x: margin + CGFloat(boardPoint.x) * scale, y: margin + CGFloat(boardPoint.y) * scale)
            }

            // Inner border line.
            let borderRect = surfaceRect.insetBy(dx: 6, dy: 6)
            UIColor(hex: 0x5A3517, alpha: 0.85).setStroke()
            let borderPath = UIBezierPath(rect: borderRect)
            borderPath.lineWidth = 4
            borderPath.stroke()

            // Decorative centre circles.
            let centerPoint = point(BoardMetrics.center)
            UIColor(hex: 0x5A3517, alpha: 0.55).setStroke()
            for radius in [scale * 150, scale * 96, scale * 24] as [CGFloat] {
                let circle = UIBezierPath(arcCenter: centerPoint, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                circle.lineWidth = radius > 60 ? 2.5 : 3.5
                circle.stroke()
            }
            // Red centre dot.
            UIColor(hex: 0xB5432F, alpha: 0.85).setFill()
            UIBezierPath(arcCenter: centerPoint, radius: scale * 12, startAngle: 0, endAngle: .pi * 2, clockwise: true).fill()

            // Diagonal arrows from each corner pocket towards the centre.
            let inset = CGFloat(BoardMetrics.defaultPocketInset)
            let corners = BoardQuad(
                topLeft: Vec2(Double(inset), Double(inset)),
                topRight: Vec2(Double(BoardMetrics.size - Double(inset)), Double(inset)),
                bottomRight: Vec2(Double(BoardMetrics.size - Double(inset)), Double(BoardMetrics.size - Double(inset))),
                bottomLeft: Vec2(Double(inset), Double(BoardMetrics.size - Double(inset)))
            )
            UIColor(hex: 0x5A3517, alpha: 0.45).setStroke()
            for corner in corners.points {
                let start = point(corner)
                let direction = CGPoint(x: centerPoint.x - start.x, y: centerPoint.y - start.y)
                let minLength: CGFloat = 1
                let length = max(minLength, sqrt(direction.x * direction.x + direction.y * direction.y))
                let unit = CGPoint(x: direction.x / length, y: direction.y / length)
                let lineStart = CGPoint(x: start.x + unit.x * scale * 62, y: start.y + unit.y * scale * 62)
                let lineEnd = CGPoint(x: start.x + unit.x * scale * 150, y: start.y + unit.y * scale * 150)
                let path = UIBezierPath()
                path.move(to: lineStart)
                path.addLine(to: lineEnd)
                path.lineWidth = 3
                path.stroke()
            }

            // Pockets.
            for pocket in Pocket.all() {
                let pocketCenter = point(pocket.center)
                let pocketRadius = scale * CGFloat(pocket.radius) * 1.02
                let outer = UIBezierPath(arcCenter: pocketCenter, radius: pocketRadius + scale * 9, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                UIColor(hex: 0x3A2210).setFill()
                outer.fill()
                let hole = UIBezierPath(arcCenter: pocketCenter, radius: pocketRadius, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                UIColor(hex: 0x0B0906).setFill()
                hole.fill()
                // Inner shadow crescent for depth.
                let sheen = UIBezierPath(arcCenter: CGPoint(x: pocketCenter.x - pocketRadius * 0.18, y: pocketCenter.y - pocketRadius * 0.18), radius: pocketRadius * 0.55, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                UIColor(white: 1, alpha: 0.06).setFill()
                sheen.fill()
            }

            // Pieces (omitted in playable mode so pieces animate smoothly on the Canvas).
            if includePieces {
                for piece in pieces {
                    drawPiece(piece, at: point(piece.position), radius: CGFloat(piece.radius) * scale, in: cg)
                }
            }
        }

        let quad = BoardQuad(
            topLeft: Vec2(Double(margin), Double(margin)),
            topRight: Vec2(Double(margin + surface), Double(margin)),
            bottomRight: Vec2(Double(margin + surface), Double(margin + surface)),
            bottomLeft: Vec2(Double(margin), Double(margin + surface))
        )
        return DemoBoard(image: image, quad: quad, pieces: pieces)
    }

    // MARK: - Piece drawing

    private static func drawPiece(_ piece: CarromPiece, at center: CGPoint, radius: CGFloat, in cg: CGContext) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        // Drop shadow.
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: radius * 0.16), blur: radius * 0.35, color: UIColor.black.withAlphaComponent(0.38).cgColor)
        let baseColor: UIColor
        let rimColor: UIColor
        let textColor: UIColor
        switch piece.kind {
        case .white:
            baseColor = UIColor(hex: 0xF2E6CE)
            rimColor = UIColor(hex: 0xB59A72)
            textColor = UIColor(hex: 0x7A633F)
        case .black:
            baseColor = UIColor(hex: 0x2A2C2F)
            rimColor = UIColor(hex: 0x0D0E10)
            textColor = UIColor(hex: 0x9BA3AC)
        case .queen:
            baseColor = UIColor(hex: 0xC8392E)
            rimColor = UIColor(hex: 0x7C1B14)
            textColor = UIColor(hex: 0xFFE1D6)
        case .striker:
            baseColor = UIColor(hex: 0xFBF7EE)
            rimColor = UIColor(hex: 0x7FA7D8)
            textColor = UIColor(hex: 0x2A4E7C)
        }
        baseColor.setFill()
        UIBezierPath(ovalIn: rect).fill()
        cg.restoreGState()

        // Rim ring.
        rimColor.setStroke()
        let rim = UIBezierPath(ovalIn: rect.insetBy(dx: radius * 0.09, dy: radius * 0.09))
        let minRimWidth: CGFloat = 1.5
        rim.lineWidth = max(minRimWidth, radius * 0.13)
        rim.stroke()

        // Inner highlight.
        let highlightRect = CGRect(
            x: center.x - radius * 0.52,
            y: center.y - radius * 0.62,
            width: radius * 1.04,
            height: radius * 0.8
        )
        UIColor(white: 1, alpha: piece.kind == .black ? 0.08 : 0.16).setFill()
        UIBezierPath(ovalIn: highlightRect).fill()

        // Initial letter so the piece type is obvious on the demo board.
        let letter = piece.kind.shortLabel as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: radius * 0.82, weight: .heavy),
            .foregroundColor: textColor
        ]
        let textSize = letter.size(withAttributes: attributes)
        letter.draw(
            at: CGPoint(x: center.x - textSize.width / 2, y: center.y - textSize.height / 2),
            withAttributes: attributes
        )
    }
}
