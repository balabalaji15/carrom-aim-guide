import Foundation
import CarromEngine

/// A short, human-friendly interpretation of the current shot prediction.
struct ShotSummary: Equatable {
    let title: String
    let detail: String
    let isPositive: Bool
    let isWarning: Bool

    static let idle = ShotSummary(
        title: "No shot yet",
        detail: "Load a board and tap a coin to plan a shot.",
        isPositive: false,
        isWarning: false
    )

    static func make(
        solution: ShotSolution?,
        targetKind: PieceKind?,
        pockets: [Pocket]
    ) -> ShotSummary {
        guard let solution else {
            return ShotSummary(
                title: "Aim to begin",
                detail: "Drag on the board or use Snap to pot to rotate the striker.",
                isPositive: false,
                isWarning: false
            )
        }

        func pocketName(_ index: Int?) -> String {
            guard let index, let pocket = pockets.first(where: { $0.index == index }) else { return "pocket" }
            return pocket.name
        }

        let cutText: String
        if let cut = solution.cutAngleDegrees {
            cutText = String(format: "%.1f° cut", cut)
        } else {
            cutText = ""
        }
        let label = targetKind?.displayName.lowercased() ?? "coin"

        switch solution.verdict {
        case .targetPotted(let pocketIndex):
            return ShotSummary(
                title: "Pot planned · \(pocketName(pocketIndex))",
                detail: cutText.isEmpty ? "The \(label) is struck first and drops." : "The \(label) is struck first with a \(cutText).",
                isPositive: true,
                isWarning: false
            )
        case .targetHitNotPotted:
            return ShotSummary(
                title: "Target hit — no pocket",
                detail: "The \(label) is struck first but stays on the board. Adjust the aim or try another pocket.",
                isPositive: false,
                isWarning: true
            )
        case .hitOtherCoin:
            return ShotSummary(
                title: "Wrong coin first",
                detail: "The striker reaches another coin before your target. Try another pocket or free the line.",
                isPositive: false,
                isWarning: true
            )
        case .noCoinHit:
            return ShotSummary(
                title: "No coin on this line",
                detail: "Rotate toward a coin, increase guide length, or check that collision prediction is on.",
                isPositive: false,
                isWarning: false
            )
        case .noTarget:
            return ShotSummary(
                title: "Free aim",
                detail: "Tap a coin to set a target and plan a pot, or keep aiming freely.",
                isPositive: false,
                isWarning: false
            )
        }
    }
}

/// Paragraph-length explanation of why a direct pot could not be planned.
enum AutoAimIssueText {
    static func describe(_ issue: AutoAimIssue, coins: [CarromPiece]) -> String {
        switch issue {
        case .strikerPathBlocked(let id), .coinPathBlocked(let id):
            if let piece = coins.first(where: { $0.id == id }) {
                let base = issue.message
                return base.replacingOccurrences(of: "Another coin", with: "A \(piece.kind.displayName.lowercased())")
            }
            return issue.message
        default:
            return issue.message
        }
    }
}
