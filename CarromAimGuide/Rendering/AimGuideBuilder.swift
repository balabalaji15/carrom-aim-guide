import UIKit
import CarromEngine

/// Turns a `GuideInput` (board geometry + pieces + prediction + settings) into a platform-neutral
/// `GuidePlan` of strokes, rings and labels. Both the SwiftUI canvas and the Core Graphics PiP
/// compositor render the exact same plan, so the interactive guide and the floating guide match.
enum AimGuideBuilder {

    /// Board-space distance from the striker centre to the draggable aim handle.
    static let handleBoardDistance: Double = 165
    /// Hit-test radius of the handle in display points.
    static let handleHitRadiusPoints: CGFloat = 26

    // MARK: - Handle geometry (shared with gesture code)

    /// Board-space position of the aim handle. It normally sits `handleBoardDistance` ahead of the
    /// striker, but is pulled closer when that would fall outside the playing surface.
    static func handleBoardPoint(striker: Vec2, aimAngle: Double, boardSize: Double) -> Vec2 {
        let direction = Vec2(cos(aimAngle), sin(aimAngle))
        let bounds = 16.0
        var distance = handleBoardDistance

        if direction.x > 1e-6 {
            distance = min(distance, (boardSize - bounds - striker.x) / direction.x)
        } else if direction.x < -1e-6 {
            distance = min(distance, (bounds - striker.x) / direction.x)
        }
        if direction.y > 1e-6 {
            distance = min(distance, (boardSize - bounds - striker.y) / direction.y)
        } else if direction.y < -1e-6 {
            distance = min(distance, (bounds - striker.y) / direction.y)
        }
        let minHandleDistance: Double = 52
        distance = max(minHandleDistance, min(handleBoardDistance, distance))
        return striker + direction * distance
    }

    // MARK: - Plan

    /// Builds the overlay plan.
    /// - Parameters:
    ///   - input: Snapshot of the board, the prediction and the user's settings.
    ///   - unit: Source pixels per *display point*. A stroke of `lineWidth` points becomes
    ///     `lineWidth * unit` source pixels, so the guide keeps a constant on-screen weight
    ///     regardless of how large the source image is displayed.
    static func build(_ input: GuideInput, unit: CGFloat) -> GuidePlan {
        var plan = GuidePlan()
        let geometry = input.geometry
        let settings = input.settings
        let boardSize = geometry.size
        let minUnit: CGFloat = 0.01
        let safeUnit = max(minUnit, unit)
        let minLineWidth: Double = 1
        let lineWidth = CGFloat(max(minLineWidth, settings.lineWidth)) * safeUnit
        let lineOpacity = CGFloat(GeometryMath.clamp(settings.lineOpacity, 0.05, 1))
        let dashScale = safeUnit
        let alignmentActive = input.isAlignmentLocked && settings.alignmentAssistEnabled

        func imagePoint(_ boardPoint: Vec2) -> Vec2 { geometry.imagePoint(fromBoard: boardPoint) }

        /// Converts a board-space radius at `boardCenter` into an image-space radius in pixels.
        func imageRadius(boardCenter: Vec2, boardRadius: Double) -> CGFloat {
            let center = geometry.imagePoint(fromBoard: boardCenter)
            let alongX = geometry.imagePoint(fromBoard: boardCenter + Vec2(boardRadius, 0))
            let alongY = geometry.imagePoint(fromBoard: boardCenter + Vec2(0, boardRadius))
            let value = (center.distance(to: alongX) + center.distance(to: alongY)) / 2
            let minImageRadius: Double = 1
            return CGFloat(max(minImageRadius, value))
        }

        // 1. Pocket rings.
        let pockets = settings.pockets
        for pocket in pockets {
            let center = imagePoint(pocket.center)
            let radius = imageRadius(boardCenter: pocket.center, boardRadius: pocket.radius)
            let isSelected = pocket.index == input.selectedPocketIndex
            plan.rings.append(
                GuideRing(
                    center: center,
                    radius: radius,
                    role: isSelected ? .pocketSelected : .pocket,
                    width: (isSelected ? 2.4 : 1.3) * safeUnit,
                    dash: isSelected ? [] : [5 * dashScale, 5 * dashScale],
                    opacity: isSelected ? 0.95 : 0.45,
                    fillOpacity: isSelected ? 0.10 : 0
                )
            )
            if isSelected {
                plan.labels.append(
                    GuideLabel(
                        text: pocket.shortName,
                        anchor: Vec2(center.x + Double(radius) * 0.78, center.y + Double(radius) * 0.78),
                        role: .pocketSelected,
                        fontSize: 11 * safeUnit
                    )
                )
            }
        }

        // 2. Coin outlines, with the target highlighted.
        let targetID = input.targetCoinID
        for coin in input.coins {
            let center = imagePoint(coin.position)
            let radius = imageRadius(boardCenter: coin.position, boardRadius: coin.radius)
            if coin.id == targetID {
                plan.rings.append(
                    GuideRing(
                        center: center,
                        radius: radius + 5 * safeUnit,
                        role: .target,
                        width: 2.6 * safeUnit,
                        dash: [],
                        opacity: 0.95
                    )
                )
                if settings.showLabels {
                    plan.labels.append(
                        GuideLabel(
                            text: coin.kind == .queen ? "QUEEN" : "TARGET",
                            anchor: Vec2(center.x, center.y - Double(radius) - Double(15 * safeUnit)),
                            role: .target,
                            fontSize: 10.5 * safeUnit
                        )
                    )
                }
            } else {
                plan.rings.append(
                    GuideRing(
                        center: center,
                        radius: radius,
                        role: .coinOutline,
                        width: 1.2 * safeUnit,
                        dash: [],
                        opacity: 0.30
                    )
                )
            }
        }

        // 3. Striker outline.
        guard let striker = input.striker else { return plan }
        let strikerCenter = imagePoint(striker.position)
        let strikerRadius = imageRadius(boardCenter: striker.position, boardRadius: striker.radius)
        plan.rings.append(
            GuideRing(
                center: strikerCenter,
                radius: strikerRadius,
                role: .strikerOutline,
                width: 1.6 * safeUnit,
                dash: [],
                opacity: 0.85
            )
        )

        // 4. Aim handle (always available so the user can rotate the shot).
        let handleBoard = handleBoardPoint(striker: striker.position, aimAngle: input.aimAngle, boardSize: boardSize)
        let handleImage = imagePoint(handleBoard)
        plan.strokes.append(
            GuideStroke(
                points: [strikerCenter, handleImage],
                role: .stalk,
                width: 1.4 * safeUnit,
                dash: [3 * dashScale, 6 * dashScale],
                opacity: 0.55
            )
        )
        plan.rings.append(
            GuideRing(
                center: handleImage,
                radius: 11 * safeUnit,
                role: .handle,
                width: 2.6 * safeUnit,
                dash: [],
                opacity: 1.0,
                fillOpacity: 0.24
            )
        )
        plan.rings.append(
            GuideRing(
                center: handleImage,
                radius: 3.4 * safeUnit,
                role: .handle,
                width: 0,
                dash: [],
                opacity: 1,
                fillOpacity: 0.95
            )
        )

        guard let solution = input.solution, let strikerPath = solution.strikerPath, strikerPath.points.count >= 2 else {
            return plan
        }

        // 5. Primary aiming segment: striker start → ghost ball / cushion / guide end.
        let approachStart = imagePoint(strikerPath.points[0])
        let approachEnd = imagePoint(strikerPath.points[1])
        plan.strokes.append(
            GuideStroke(
                points: [approachStart, approachEnd],
                role: .aim,
                width: lineWidth,
                dash: [],
                opacity: lineOpacity
            )
        )
        if settings.showArrow {
            addArrowhead(
                to: &plan,
                from: approachStart,
                to: approachEnd,
                role: .aim,
                size: 15 * safeUnit,
                width: lineWidth,
                opacity: lineOpacity
            )
        }

        // 6. Striker continuation: deflection after contact and/or cushion rebounds.
        if settings.showTrajectories, strikerPath.points.count >= 3 {
            let pivot = strikerPath.hitIndex ?? 1
            if pivot + 1 < strikerPath.points.count {
                let from = imagePoint(strikerPath.points[pivot])
                let to = imagePoint(strikerPath.points[pivot + 1])
                let role: GuideRole = strikerPath.hitIndex != nil ? .deflection : .rebound
                plan.strokes.append(
                    GuideStroke(
                        points: [from, to],
                        role: role,
                        width: lineWidth * 0.8,
                        dash: [9 * dashScale, 7 * dashScale],
                        opacity: lineOpacity * 0.82
                    )
                )
                addArrowhead(
                    to: &plan,
                    from: from,
                    to: to,
                    role: role,
                    size: 11 * safeUnit,
                    width: lineWidth * 0.8,
                    opacity: lineOpacity * 0.82
                )
            }
            var index = pivot + 1
            while index + 1 < strikerPath.points.count {
                let from = imagePoint(strikerPath.points[index])
                let to = imagePoint(strikerPath.points[index + 1])
                plan.strokes.append(
                    GuideStroke(
                        points: [from, to],
                        role: .rebound,
                        width: lineWidth * 0.7,
                        dash: [7 * dashScale, 7 * dashScale],
                        opacity: lineOpacity * 0.6
                    )
                )
                index += 1
            }
        }

        // 7. Ghost ball (where the striker's centre sits at contact).
        if settings.showCollisionPrediction, let ghost = solution.ghostBallCenter {
            plan.rings.append(
                GuideRing(
                    center: imagePoint(ghost),
                    radius: imageRadius(boardCenter: ghost, boardRadius: striker.radius),
                    role: .ghost,
                    width: 2.0 * safeUnit,
                    dash: [6 * dashScale, 5 * dashScale],
                    opacity: 0.9,
                    fillOpacity: 0.07
                )
            )
        }

        // 7b. Alignment assist: lock ring, line-of-centres rail and cut-angle arc.
        if alignmentActive, let ghost = solution.ghostBallCenter {
            let ghostImage = imagePoint(ghost)
            let ghostRadius = imageRadius(boardCenter: ghost, boardRadius: striker.radius)
            plan.rings.append(
                GuideRing(
                    center: ghostImage,
                    radius: ghostRadius + 7 * safeUnit,
                    role: .alignment,
                    width: 1.8 * safeUnit,
                    dash: [],
                    opacity: 0.9,
                    fillOpacity: 0.05
                )
            )
            if settings.showLabels {
                plan.labels.append(
                    GuideLabel(
                        text: "ALIGNED",
                        anchor: Vec2(ghostImage.x, ghostImage.y + Double(ghostRadius) + Double(16 * safeUnit)),
                        role: .alignment,
                        fontSize: 10.5 * safeUnit
                    )
                )
            }
            if let firstID = solution.firstHitCoinID,
               let coin = input.coins.first(where: { $0.id == firstID }) {
                let coinImage = imagePoint(coin.position)
                plan.strokes.append(
                    GuideStroke(
                        points: [ghostImage, coinImage],
                        role: .alignment,
                        width: lineWidth * 0.55,
                        dash: [5 * dashScale, 5 * dashScale],
                        opacity: lineOpacity * 0.8
                    )
                )

                // Cut-angle arc between the incoming striker direction and the coin's departure line.
                let incoming = Vec2(cos(input.aimAngle), sin(input.aimAngle))
                let outgoing = (coin.position - ghost).normalized
                if outgoing.length > 0.5 {
                    let startAngle = incoming.angle
                    let sweep = GeometryMath.shortestAngleDelta(from: startAngle, to: outgoing.angle)
                    if abs(sweep) > 0.035 && abs(sweep) < Double.pi - 0.05 {
                        let arcRadius = max(24.0, striker.radius * 0.95)
                        let steps = max(6, Int((abs(sweep) / 0.12).rounded(.up)))
                        var arcPoints: [Vec2] = []
                        for step in 0...steps {
                            let t = Double(step) / Double(steps)
                            let angle = startAngle + sweep * t
                            let boardPoint = ghost + Vec2(cos(angle), sin(angle)) * arcRadius
                            arcPoints.append(imagePoint(boardPoint))
                        }
                        plan.strokes.append(
                            GuideStroke(
                                points: arcPoints,
                                role: .alignment,
                                width: 1.6 * safeUnit,
                                dash: [],
                                opacity: 0.9
                            )
                        )
                    }
                }
            }
        }

        // 8. First contacted coin's predicted path.
        if settings.showTrajectories, let coinPath = solution.coinPath, coinPath.points.count >= 2 {
            let isTarget = targetID != nil && solution.firstHitCoinID == targetID
            let role: GuideRole = isTarget ? .coinPath : .coinPathAlt
            let from = imagePoint(coinPath.points[0])
            let to = imagePoint(coinPath.points[1])
            plan.strokes.append(
                GuideStroke(
                    points: [from, to],
                    role: role,
                    width: lineWidth * 0.9,
                    dash: [],
                    opacity: lineOpacity * 0.95
                )
            )
            addArrowhead(
                to: &plan,
                from: from,
                to: to,
                role: role,
                size: 12 * safeUnit,
                width: lineWidth * 0.9,
                opacity: lineOpacity * 0.95
            )

            // Coin rebound legs (drawn dashed and progressively fainter).
            if coinPath.points.count >= 3 {
                for index in 1..<(coinPath.points.count - 1) {
                    let legFrom = imagePoint(coinPath.points[index])
                    let legTo = imagePoint(coinPath.points[index + 1])
                    plan.strokes.append(
                        GuideStroke(
                            points: [legFrom, legTo],
                            role: role,
                            width: lineWidth * 0.7,
                            dash: [8 * dashScale, 7 * dashScale],
                            opacity: lineOpacity * 0.62
                        )
                    )
                }
            }

            // Pocketed marker.
            if let pocketIndex = coinPath.pocketIndex, let pocket = pockets.first(where: { $0.index == pocketIndex }) {
                let pocketCenter = imagePoint(pocket.center)
                let pocketRadius = imageRadius(boardCenter: pocket.center, boardRadius: pocket.radius)
                plan.rings.append(
                    GuideRing(
                        center: pocketCenter,
                        radius: pocketRadius * 0.55,
                        role: .success,
                        width: 0,
                        dash: [],
                        opacity: 0,
                        fillOpacity: 0.55
                    )
                )
                addPocketBrackets(
                    to: &plan,
                    center: pocketCenter,
                    radius: pocketRadius * 1.12,
                    role: alignmentActive ? .alignment : .success,
                    width: 2.0 * safeUnit,
                    opacity: 0.95
                )
                if settings.showLabels {
                    plan.labels.append(
                        GuideLabel(
                            text: "POT",
                            anchor: Vec2(pocketCenter.x, pocketCenter.y - Double(pocketRadius) - Double(12 * safeUnit)),
                            role: .success,
                            fontSize: 11 * safeUnit
                        )
                    )
                }
            }
        }

        // 8b. Secondary / chain coin collision paths (2nd, 3rd, ... connected coins).
        if settings.showTrajectories && settings.showCollisionPrediction && !solution.secondaryCoinPaths.isEmpty {
            for (offset, secondary) in solution.secondaryCoinPaths.enumerated() {
                guard secondary.path.points.count >= 2 else { continue }
                let role: GuideRole = secondary.chainDepth == 1 ? .chainPath1 : .chainPath2
                let widthScale = max(0.55, 0.85 - Double(secondary.chainDepth - 1) * 0.12)
                let segWidth = lineWidth * CGFloat(widthScale)
                let baseOpacity = lineOpacity * CGFloat(max(0.55, 0.92 - Double(secondary.chainDepth - 1) * 0.12))

                // Contact ring where the impacting coin hit this coin.
                if let contact = secondary.contactPoint {
                    let contactRadius: Double = input.coins.first(where: { $0.id == secondary.coinID })?.radius ?? BoardMetrics.defaultCoinRadius
                    plan.rings.append(
                        GuideRing(
                            center: imagePoint(contact),
                            radius: imageRadius(boardCenter: contact, boardRadius: contactRadius),
                            role: role,
                            width: 1.8 * safeUnit,
                            dash: [4 * dashScale, 4 * dashScale],
                            opacity: baseOpacity * 0.85,
                            fillOpacity: 0.08
                        )
                    )
                }

                // Highlight the secondary coin outline so it's clear which coin moves.
                if let coin = input.coins.first(where: { $0.id == secondary.coinID }) {
                    let coinCenter = imagePoint(coin.position)
                    let coinRadius = imageRadius(boardCenter: coin.position, boardRadius: coin.radius)
                    plan.rings.append(
                        GuideRing(
                            center: coinCenter,
                            radius: coinRadius + 3 * safeUnit,
                            role: role,
                            width: 2.0 * safeUnit,
                            dash: [],
                            opacity: baseOpacity,
                            fillOpacity: 0.05
                        )
                    )
                    if settings.showLabels {
                        plan.labels.append(
                            GuideLabel(
                                text: "\(offset + 2)",
                                anchor: Vec2(coinCenter.x, coinCenter.y - Double(coinRadius) - Double(11 * safeUnit)),
                                role: role,
                                fontSize: 10 * safeUnit
                            )
                        )
                    }
                }

                // Primary departure segment + arrowhead.
                let from = imagePoint(secondary.path.points[0])
                let to = imagePoint(secondary.path.points[1])
                plan.strokes.append(
                    GuideStroke(
                        points: [from, to],
                        role: role,
                        width: segWidth,
                        dash: [],
                        opacity: baseOpacity
                    )
                )
                addArrowhead(
                    to: &plan,
                    from: from,
                    to: to,
                    role: role,
                    size: 10.5 * safeUnit,
                    width: segWidth,
                    opacity: baseOpacity
                )

                // Rebound / deflection continuation legs (dashed).
                if secondary.path.points.count >= 3 {
                    for index in 1..<(secondary.path.points.count - 1) {
                        let legFrom = imagePoint(secondary.path.points[index])
                        let legTo = imagePoint(secondary.path.points[index + 1])
                        plan.strokes.append(
                            GuideStroke(
                                points: [legFrom, legTo],
                                role: role,
                                width: segWidth * 0.8,
                                dash: [7 * dashScale, 6 * dashScale],
                                opacity: baseOpacity * 0.65
                            )
                        )
                    }
                }

                // Pocketed indicator if a chain coin drops into a pocket!
                if let pocketIndex = secondary.path.pocketIndex,
                   let pocket = pockets.first(where: { $0.index == pocketIndex }) {
                    let pocketCenter = imagePoint(pocket.center)
                    let pocketRadius = imageRadius(boardCenter: pocket.center, boardRadius: pocket.radius)
                    plan.rings.append(
                        GuideRing(
                            center: pocketCenter,
                            radius: pocketRadius * 0.55,
                            role: .success,
                            width: 0,
                            dash: [],
                            opacity: 0,
                            fillOpacity: 0.55
                        )
                    )
                    addPocketBrackets(
                        to: &plan,
                        center: pocketCenter,
                        radius: pocketRadius * 1.12,
                        role: .success,
                        width: 1.8 * safeUnit,
                        opacity: 0.9
                    )
                    if settings.showLabels {
                        plan.labels.append(
                            GuideLabel(
                                text: "POT",
                                anchor: Vec2(pocketCenter.x, pocketCenter.y - Double(pocketRadius) - Double(12 * safeUnit)),
                                role: .success,
                                fontSize: 10.5 * safeUnit
                            )
                        )
                    }
                }
            }
        }

        // 9. Cut-angle tag near the ghost ball.
        if settings.showLabels,
           let ghost = solution.ghostBallCenter,
           let cut = solution.cutAngleDegrees,
           solution.firstHitCoinID != nil {
            let ghostImage = imagePoint(ghost)
            let ghostRadius = imageRadius(boardCenter: ghost, boardRadius: striker.radius)
            let text = String(format: "%.0f° cut", cut)
            plan.labels.append(
                GuideLabel(
                    text: text,
                    anchor: Vec2(ghostImage.x - Double(ghostRadius) - Double(6 * safeUnit), ghostImage.y - Double(16 * safeUnit)),
                    role: .label,
                    fontSize: 11 * safeUnit
                )
            )
        }

        return plan
    }

    // MARK: - Pocket brackets

    /// Draws four square corner brackets around a pocket so a predicted pot is unmistakable.
    private static func addPocketBrackets(
        to plan: inout GuidePlan,
        center: Vec2,
        radius: CGFloat,
        role: GuideRole,
        width: CGFloat,
        opacity: CGFloat
    ) {
        let r = Double(radius)
        guard r > 1 else { return }
        let arm = r * 0.58
        let signs: [Double] = [-1, 1]
        for signX in signs {
            for signY in signs {
                let corner = Vec2(center.x + signX * r, center.y + signY * r)
                let horizontal = Vec2(corner.x - signX * arm, corner.y)
                let vertical = Vec2(corner.x, corner.y - signY * arm)
                plan.strokes.append(
                    GuideStroke(
                        points: [horizontal, corner, vertical],
                        role: role,
                        width: width,
                        dash: [],
                        opacity: opacity
                    )
                )
            }
        }
    }

    // MARK: - Arrowheads

    /// Appends a V-shaped arrowhead at `to`, pointing along `from → to`.
    private static func addArrowhead(
        to plan: inout GuidePlan,
        from: Vec2,
        to: Vec2,
        role: GuideRole,
        size: CGFloat,
        width: CGFloat,
        opacity: CGFloat
    ) {
        let delta = to - from
        let length = delta.length
        guard length > Double(size) * 0.9, length > 1e-6 else { return }
        let direction = delta / length
        let perpendicular = Vec2(-direction.y, direction.x)
        let back = to - direction * Double(size)
        let halfWidth = Double(size) * 0.52
        let left = back + perpendicular * halfWidth
        let right = back - perpendicular * halfWidth
        plan.strokes.append(
            GuideStroke(
                points: [left, to, right],
                role: role,
                width: width,
                dash: [],
                opacity: opacity
            )
        )
    }
}
