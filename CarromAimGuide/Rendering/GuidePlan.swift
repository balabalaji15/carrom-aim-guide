import UIKit
import CarromEngine

/// Semantic colour roles used by guide primitives. The concrete colour comes from `GuidePalette`.
enum GuideRole {
    case aim
    case stalk
    case handle
    case ghost
    case target
    case coinOutline
    case strikerOutline
    case pocket
    case pocketSelected
    case coinPath
    case coinPathAlt
    case chainPath1
    case chainPath2
    case deflection
    case rebound
    case success
    case alignment
    case label
    case warning
}

/// Maps guide roles to concrete colours, honouring the user's chosen aim-line colour.
enum GuidePalette {
    static func color(for role: GuideRole, settings: AimSettings) -> UIColor {
        let accent = UIColor(hexString: settings.lineColorHex) ?? UIColor(hex: 0xC6FF3D)
        switch role {
        case .aim, .handle:
            return accent
        case .stalk, .ghost, .coinOutline, .strikerOutline, .pocket, .label:
            return UIColor.white
        case .target, .pocketSelected:
            return UIColor(hex: 0xFFC857)
        case .coinPath:
            return UIColor(hex: 0x5CE1E6)
        case .coinPathAlt:
            return UIColor(hex: 0xFF9F6B)
        case .chainPath1:
            return UIColor(hex: 0xFF6BCE)
        case .chainPath2:
            return UIColor(hex: 0xB388FF)
        case .deflection, .rebound:
            return UIColor(hex: 0x9DB9FF)
        case .success:
            return UIColor(hex: 0x7CFFB2)
        case .alignment:
            return UIColor(hex: 0x8AF7FF)
        case .warning:
            return UIColor(hex: 0xFF7A6B)
        }
    }
}

/// A polyline primitive. All lengths are in *source-image pixels at the plan's styling scale*
/// (see `AimGuideBuilder.build(_:unit:)`), so renderers only need one uniform scale factor.
struct GuideStroke {
    var points: [Vec2]
    var role: GuideRole
    var width: CGFloat
    var dash: [CGFloat] = []
    var opacity: CGFloat = 1
}

/// A circle primitive (outline and/or soft fill).
struct GuideRing {
    var center: Vec2
    var radius: CGFloat
    var role: GuideRole
    var width: CGFloat
    var dash: [CGFloat] = []
    var opacity: CGFloat = 1
    var fillOpacity: CGFloat = 0
}

/// A short text tag anchored at a point.
struct GuideLabel {
    var text: String
    var anchor: Vec2
    var role: GuideRole
    var fontSize: CGFloat
}

/// Everything needed to draw the guidance overlay for one frame.
struct GuidePlan {
    var strokes: [GuideStroke] = []
    var rings: [GuideRing] = []
    var labels: [GuideLabel] = []

    var isEmpty: Bool { strokes.isEmpty && rings.isEmpty && labels.isEmpty }
}

/// The immutable snapshot the builder needs. Used by both the interactive session and live mode.
struct GuideInput {
    var geometry: BoardGeometry
    var striker: CarromPiece?
    var coins: [CarromPiece]
    var targetCoinID: UUID?
    var selectedPocketIndex: Int?
    var aimAngle: Double
    var solution: ShotSolution?
    var settings: AimSettings
    /// True while the magnetic alignment assist is locked onto a pot.
    var isAlignmentLocked: Bool = false
}
