import Foundation

/// All user-configurable aiming preferences.
///
/// The settings live in the engine package so trajectory behaviour (guide length,
/// collision prediction, rebounds) and board geometry (pocket model) are unit-testable
/// without UIKit or SwiftUI. The app persists this value as JSON in `UserDefaults`.
public struct AimSettings: Codable, Equatable, Sendable {
    // MARK: Appearance
    /// Accent colour of the primary aiming line in `#RRGGBB` form.
    public var lineColorHex: String
    /// Aiming line thickness in points (1...10).
    public var lineWidth: Double
    /// Aiming line opacity (0.15...1.0).
    public var lineOpacity: Double
    /// Maximum length of the straight aiming guide in board units (150...1500).
    public var guideLength: Double
    /// Draws an arrow head at the end of the guide.
    public var showArrow: Bool
    /// Shows predicted coin / deflection trajectories.
    public var showTrajectories: Bool
    /// Computes and draws coin collisions (ghost ball + impact).
    public var showCollisionPrediction: Bool
    /// Continues paths after cushion contact.
    public var showReboundPrediction: Bool
    /// Maximum number of cushion rebounds to draw (0...3).
    public var reboundCount: Int
    /// Draws compact labels such as "S", "T" and the cut angle.
    public var showLabels: Bool

    // MARK: Interaction
    /// Drag-to-aim rotation multiplier (0.25...2.5).
    public var sensitivity: Double
    /// Magnetically locks the guide when the dragged aim is near a feasible pot.
    public var alignmentAssistEnabled: Bool
    /// Half-width of the alignment lock window in degrees (1...12).
    public var alignmentSnapDegrees: Double

    // MARK: Board model
    /// Capture radius of each corner pocket, in board units (20...80).
    public var pocketRadius: Double
    /// Diagonal inset of pocket centres from the board corners, in board units (20...110).
    public var pocketInset: Double

    public init() {
        self.lineColorHex = "#C6FF3D"
        self.lineWidth = 3.5
        self.lineOpacity = 0.95
        self.guideLength = 1000
        self.showArrow = true
        self.showTrajectories = true
        self.showCollisionPrediction = true
        self.showReboundPrediction = true
        self.reboundCount = 1
        self.showLabels = true
        self.sensitivity = 1.0
        self.alignmentAssistEnabled = true
        self.alignmentSnapDegrees = 5.0
        self.pocketRadius = BoardMetrics.defaultPocketRadius
        self.pocketInset = BoardMetrics.defaultPocketInset
    }

    public static let `default` = AimSettings()

    public static let lineColorPresets: [String] = [
        "#C6FF3D", "#5CE1E6", "#FFFFFF", "#FFC857", "#FF6B9A", "#FF8A3D"
    ]

    /// The four pockets implied by the current board model.
    public var pockets: [Pocket] {
        Pocket.all(inset: pocketInset, radius: pocketRadius)
    }

    /// Number of cushion rebounds the engine should simulate, taking the toggle into account.
    public var effectiveReboundCount: Int {
        showReboundPrediction ? reboundCount : 0
    }

    /// Returns a copy with every value clamped to a safe range and the colour normalised.
    public func sanitized() -> AimSettings {
        var copy = self
        copy.lineColorHex = AimSettings.normalizedHex(lineColorHex) ?? AimSettings.default.lineColorHex
        copy.lineWidth = GeometryMath.clamp(lineWidth, 1.0, 10.0)
        copy.lineOpacity = GeometryMath.clamp(lineOpacity, 0.15, 1.0)
        copy.guideLength = GeometryMath.clamp(guideLength, 150.0, 1500.0)
        copy.reboundCount = min(3, max(0, reboundCount))
        copy.sensitivity = GeometryMath.clamp(sensitivity, 0.25, 2.5)
        copy.alignmentSnapDegrees = GeometryMath.clamp(alignmentSnapDegrees, 1.0, 12.0)
        copy.pocketRadius = GeometryMath.clamp(pocketRadius, 20.0, 80.0)
        copy.pocketInset = GeometryMath.clamp(pocketInset, 20.0, 110.0)
        return copy
    }

    /// Accepts `RRGGBB` or `#RRGGBB` (any case) and returns `#RRGGBB`, or `nil` if invalid.
    public static func normalizedHex(_ raw: String) -> String? {
        var hex = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "#" + hex
    }

    // MARK: Codable (forward-compatible decoding)

    private enum CodingKeys: String, CodingKey {
        case lineColorHex, lineWidth, lineOpacity, guideLength, showArrow, showTrajectories
        case showCollisionPrediction, showReboundPrediction, reboundCount, showLabels
        case sensitivity, alignmentAssistEnabled, alignmentSnapDegrees, pocketRadius, pocketInset
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AimSettings()
        self.lineColorHex = try container.decodeIfPresent(String.self, forKey: .lineColorHex) ?? defaults.lineColorHex
        self.lineWidth = try container.decodeIfPresent(Double.self, forKey: .lineWidth) ?? defaults.lineWidth
        self.lineOpacity = try container.decodeIfPresent(Double.self, forKey: .lineOpacity) ?? defaults.lineOpacity
        self.guideLength = try container.decodeIfPresent(Double.self, forKey: .guideLength) ?? defaults.guideLength
        self.showArrow = try container.decodeIfPresent(Bool.self, forKey: .showArrow) ?? defaults.showArrow
        self.showTrajectories = try container.decodeIfPresent(Bool.self, forKey: .showTrajectories) ?? defaults.showTrajectories
        self.showCollisionPrediction = try container.decodeIfPresent(Bool.self, forKey: .showCollisionPrediction) ?? defaults.showCollisionPrediction
        self.showReboundPrediction = try container.decodeIfPresent(Bool.self, forKey: .showReboundPrediction) ?? defaults.showReboundPrediction
        self.reboundCount = try container.decodeIfPresent(Int.self, forKey: .reboundCount) ?? defaults.reboundCount
        self.showLabels = try container.decodeIfPresent(Bool.self, forKey: .showLabels) ?? defaults.showLabels
        self.sensitivity = try container.decodeIfPresent(Double.self, forKey: .sensitivity) ?? defaults.sensitivity
        self.alignmentAssistEnabled = try container.decodeIfPresent(Bool.self, forKey: .alignmentAssistEnabled) ?? defaults.alignmentAssistEnabled
        self.alignmentSnapDegrees = try container.decodeIfPresent(Double.self, forKey: .alignmentSnapDegrees) ?? defaults.alignmentSnapDegrees
        self.pocketRadius = try container.decodeIfPresent(Double.self, forKey: .pocketRadius) ?? defaults.pocketRadius
        self.pocketInset = try container.decodeIfPresent(Double.self, forKey: .pocketInset) ?? defaults.pocketInset
        self = sanitized()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(lineColorHex, forKey: .lineColorHex)
        try container.encode(lineWidth, forKey: .lineWidth)
        try container.encode(lineOpacity, forKey: .lineOpacity)
        try container.encode(guideLength, forKey: .guideLength)
        try container.encode(showArrow, forKey: .showArrow)
        try container.encode(showTrajectories, forKey: .showTrajectories)
        try container.encode(showCollisionPrediction, forKey: .showCollisionPrediction)
        try container.encode(showReboundPrediction, forKey: .showReboundPrediction)
        try container.encode(reboundCount, forKey: .reboundCount)
        try container.encode(showLabels, forKey: .showLabels)
        try container.encode(sensitivity, forKey: .sensitivity)
        try container.encode(alignmentAssistEnabled, forKey: .alignmentAssistEnabled)
        try container.encode(alignmentSnapDegrees, forKey: .alignmentSnapDegrees)
        try container.encode(pocketRadius, forKey: .pocketRadius)
        try container.encode(pocketInset, forKey: .pocketInset)
    }
}
