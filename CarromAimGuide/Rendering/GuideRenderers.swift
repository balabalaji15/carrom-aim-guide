import SwiftUI
import UIKit
import CarromEngine

// MARK: - SwiftUI Canvas rendering

extension GuidePlan {
    /// Draws the plan into a SwiftUI `GraphicsContext`.
    /// - Parameters:
    ///   - scale: Output points per source-image pixel (the canvas draws at `imageRect` scale).
    ///   - offset: Top-left corner of the drawn image inside the canvas, in points.
    func draw(in context: inout GraphicsContext, settings: AimSettings, scale: CGFloat, offset: CGPoint = .zero) {
        func point(_ value: Vec2) -> CGPoint {
            CGPoint(x: offset.x + CGFloat(value.x) * scale, y: offset.y + CGFloat(value.y) * scale)
        }

        // Rings first (soft fills, then outlines).
        for ring in rings {
            let center = point(ring.center)
            let radius = max(0.5, ring.radius * scale)
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            let path = Path(ellipseIn: rect)
            let baseColor = Color(uiColor: GuidePalette.color(for: ring.role, settings: settings))
            if ring.fillOpacity > 0 {
                context.fill(path, with: .color(baseColor.opacity(Double(ring.fillOpacity))))
            }
            if ring.width > 0 {
                let style = StrokeStyle(
                    lineWidth: max(0.8, ring.width * scale),
                    lineCap: .round,
                    lineJoin: .round,
                    dash: ring.dash.map { $0 * scale }
                )
                context.stroke(path, with: .color(baseColor.opacity(Double(ring.opacity))), style: style)
            }
        }

        // Strokes.
        for stroke in strokes {
            guard let first = stroke.points.first else { continue }
            var path = Path()
            path.move(to: point(first))
            for vertex in stroke.points.dropFirst() {
                path.addLine(to: point(vertex))
            }
            let style = StrokeStyle(
                lineWidth: max(0.8, stroke.width * scale),
                lineCap: .round,
                lineJoin: .round,
                dash: stroke.dash.map { $0 * scale }
            )
            let color = Color(uiColor: GuidePalette.color(for: stroke.role, settings: settings))
            context.stroke(path, with: .color(color.opacity(Double(stroke.opacity))), style: style)
        }

        // Labels with a soft shadow so they stay legible on any screenshot.
        for label in labels {
            let anchor = point(label.anchor)
            let fontSize = max(8, label.fontSize * scale)
            let color = Color(uiColor: GuidePalette.color(for: label.role, settings: settings))
            let text = Text(label.text)
                .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                .foregroundStyle(color)
            var shadowed = context
            shadowed.addFilter(.shadow(color: Color.black.opacity(0.8), radius: 2.5, x: 0, y: 1))
            shadowed.draw(text, at: anchor, anchor: .center)
        }
    }
}

// MARK: - Core Graphics rendering (PiP frames and exported snapshots)

/// Draws a `GuidePlan` into a UIKit-oriented `CGContext` (origin top-left, Y down), such as the
/// one provided by `UIGraphicsImageRenderer`. Labels are rendered with UIKit text drawing so the
/// same rounded, shadowed typography appears in the floating PiP guide.
enum CGPlanPainter {
    static func draw(
        _ plan: GuidePlan,
        settings: AimSettings,
        in context: CGContext,
        scale: CGFloat,
        offset: CGPoint = .zero
    ) {
        func point(_ value: Vec2) -> CGPoint {
            CGPoint(x: offset.x + CGFloat(value.x) * scale, y: offset.y + CGFloat(value.y) * scale)
        }

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Rings.
        for ring in plan.rings {
            let center = point(ring.center)
            let radius = max(0.5, ring.radius * scale)
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            let baseColor = GuidePalette.color(for: ring.role, settings: settings)

            if ring.fillOpacity > 0 {
                context.setFillColor(baseColor.withAlphaComponent(CGFloat(ring.fillOpacity)).cgColor)
                context.beginPath()
                context.addEllipse(in: rect)
                context.fillPath()
            }
            if ring.width > 0 {
                context.setStrokeColor(baseColor.withAlphaComponent(CGFloat(ring.opacity)).cgColor)
                context.setLineWidth(max(0.8, ring.width * scale))
                context.setLineDash(phase: 0, lengths: ring.dash.map { $0 * scale })
                context.beginPath()
                context.addEllipse(in: rect)
                context.strokePath()
            }
        }

        // Strokes.
        for stroke in plan.strokes {
            guard let first = stroke.points.first, stroke.points.count >= 2 else { continue }
            let color = GuidePalette.color(for: stroke.role, settings: settings)
            context.setStrokeColor(color.withAlphaComponent(CGFloat(stroke.opacity)).cgColor)
            context.setLineWidth(max(0.8, stroke.width * scale))
            context.setLineDash(phase: 0, lengths: stroke.dash.map { $0 * scale })
            context.beginPath()
            context.move(to: point(first))
            for vertex in stroke.points.dropFirst() {
                context.addLine(to: point(vertex))
            }
            context.strokePath()
        }

        context.restoreGState()

        // Labels.
        for label in plan.labels {
            let anchor = point(label.anchor)
            let fontSize = max(8, label.fontSize * scale)
            let color = GuidePalette.color(for: label.role, settings: settings)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
                .foregroundColor: color,
                .strokeColor: UIColor.black.withAlphaComponent(0.75),
                .strokeWidth: -3.0
            ]
            let text = label.text as NSString
            let size = text.size(withAttributes: attributes)
            text.draw(
                at: CGPoint(x: anchor.x - size.width / 2, y: anchor.y - size.height / 2),
                withAttributes: attributes
            )
        }
    }
}
