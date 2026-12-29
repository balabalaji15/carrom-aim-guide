import Foundation
import UIKit
import Combine
import CarromEngine

/// How the board is shown in the Aim Assistant.
enum BoardViewMode: String, CaseIterable, Identifiable {
    case board
    case original

    var id: String { rawValue }

    var title: String {
        switch self {
        case .board: return "Board"
        case .original: return "Screenshot"
        }
    }
}

/// The single source of truth for the imported board and the current aiming state.
///
/// Everything physical (piece positions, aim angle) lives in canonical board units so calibration
/// and view-mode changes never disturb the physics. Image-space values are derived on demand.
final class AimSession: ObservableObject {

    // MARK: Source image & calibration

    @Published private(set) var sourceImage: UIImage?
    @Published private(set) var sourceImageSize: CGSize = .zero
    @Published private(set) var rectifiedImage: UIImage?
    @Published private(set) var quad: BoardQuad?
    @Published private(set) var sourceLabel: String = "No image"

    // MARK: Pieces & aiming

    @Published private(set) var pieces: [CarromPiece] = []
    @Published var selectedTargetID: UUID?
    @Published var selectedPocketIndex: Int?
    @Published private(set) var aimAngle: Double = -Double.pi / 2
    @Published private(set) var lastAutoAimIssue: AutoAimIssue?

    // MARK: View mode

    @Published var viewMode: BoardViewMode = .board

    // MARK: Detection status

    @Published private(set) var isDetecting = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var boardDetectionSource: String = "Not detected"
    @Published private(set) var pieceDetectionSummary: String = "No pieces yet"
    @Published private(set) var detectionWarnings: [String] = []

    /// Token used to ignore stale detection callbacks after a new image is loaded.
    private var detectionToken = UUID()

    // MARK: - Derived geometry

    /// Board-to-image mapping on the original screenshot.
    var originalGeometry: BoardGeometry? {
        guard let quad else { return nil }
        return BoardGeometry(quad: quad)
    }

    /// Board-to-image mapping on the rectified board. The rectified image *is* the playing surface,
    /// so its full bounds map onto `(0...1000)²`.
    var rectifiedGeometry: BoardGeometry? {
        guard let rectifiedImage else { return nil }
        let size = ImageUtilities.pixelSize(of: rectifiedImage)
        let w = Double(size.width)
        let h = Double(size.height)
        guard w > 0, h > 0 else { return nil }
        let area = BoardQuad(
            topLeft: Vec2(0, 0),
            topRight: Vec2(w, 0),
            bottomRight: Vec2(w, h),
            bottomLeft: Vec2(0, h)
        )
        return BoardGeometry(quad: area)
    }

    /// The image currently shown on the interactive canvas.
    var presentedImage: UIImage? {
        if viewMode == .board, let rectifiedImage { return rectifiedImage }
        return sourceImage
    }

    /// The geometry matching `presentedImage`.
    var presentedGeometry: BoardGeometry? {
        if viewMode == .board, let rectifiedGeometry { return rectifiedGeometry }
        return originalGeometry
    }

    var presentedImageSize: CGSize {
        guard let presentedImage else { return .zero }
        return ImageUtilities.pixelSize(of: presentedImage)
    }

    var canShowBoardMode: Bool { rectifiedImage != nil }

    var hasBoard: Bool { sourceImage != nil && quad != nil }

    // MARK: - Piece lookups

    var striker: CarromPiece? { pieces.first { $0.kind == .striker } }

    var coins: [CarromPiece] { pieces.filter { $0.kind != .striker } }

    var selectedTarget: CarromPiece? {
        guard let selectedTargetID else { return nil }
        return coins.first { $0.id == selectedTargetID }
    }

    func piece(withID id: UUID) -> CarromPiece? {
        pieces.first { $0.id == id }
    }

    // MARK: - Trajectory

    func shotRequest(settings: AimSettings) -> ShotRequest? {
        guard let striker else { return nil }
        return ShotRequest(
            striker: striker,
            coins: coins,
            pockets: settings.pockets,
            targetCoinID: selectedTargetID,
            aimAngle: aimAngle,
            guideLength: settings.guideLength,
            maxRebounds: settings.effectiveReboundCount,
            predictsCollisions: settings.showCollisionPrediction
        )
    }

    /// The predicted shot for the current aim. Cheap enough to recompute on every render.
    func solution(settings: AimSettings) -> ShotSolution? {
        guard let request = shotRequest(settings: settings) else { return nil }
        return TrajectoryEngine.compute(request)
    }

    func summary(settings: AimSettings) -> ShotSummary {
        ShotSummary.make(
            solution: solution(settings: settings),
            targetKind: selectedTarget?.kind,
            pockets: settings.pockets
        )
    }

    // MARK: - Aiming

    func setAimAngle(_ radians: Double) {
        guard radians.isFinite else { return }
        aimAngle = GeometryMath.normalizeAngle(radians)
        lastAutoAimIssue = nil
    }

    /// Rotates the aim by `deltaRadians` scaled by the user's sensitivity setting.
    func rotateAim(by deltaRadians: Double, settings: AimSettings) {
        guard striker != nil, deltaRadians.isFinite else { return }
        aimAngle = GeometryMath.normalizeAngle(aimAngle + deltaRadians * settings.sensitivity)
        lastAutoAimIssue = nil
    }

    func nudgeAim(degrees: Double) {
        guard striker != nil else { return }
        setAimAngle(aimAngle + GeometryMath.radians(fromDegrees: degrees))
    }

    /// Toggles a coin as the target. Selecting a coin also snaps the aim to the best pot plan.
    func selectTarget(_ id: UUID?, settings: AimSettings) {
        guard let id else {
            selectedTargetID = nil
            lastAutoAimIssue = nil
            return
        }
        guard coins.contains(where: { $0.id == id }) else { return }
        if selectedTargetID == id {
            selectedTargetID = nil
            lastAutoAimIssue = nil
            return
        }
        selectedTargetID = id
        snapAim(settings: settings)
    }

    /// Toggles a pocket. If a target coin is selected the aim is immediately re-planned.
    func selectPocket(_ index: Int?, settings: AimSettings) {
        guard let index else {
            selectedPocketIndex = nil
            lastAutoAimIssue = nil
            return
        }
        if selectedPocketIndex == index {
            selectedPocketIndex = nil
            lastAutoAimIssue = nil
            return
        }
        selectedPocketIndex = index
        if selectedTargetID != nil {
            snapAim(settings: settings)
        }
    }

    /// Plans the direct pot for the selected target (and selected pocket, if any) and applies the
    /// resulting aim angle. When no pocket is selected the best feasible pocket is chosen.
    func snapAim(settings: AimSettings) {
        guard let striker else {
            lastAutoAimIssue = .noStriker
            return
        }
        guard let targetID = selectedTargetID, let target = coins.first(where: { $0.id == targetID }) else {
            lastAutoAimIssue = .noTarget
            return
        }
        let pockets = settings.pockets
        guard !pockets.isEmpty else {
            lastAutoAimIssue = .solverMismatch
            return
        }

        // A pocket is already chosen: plan for exactly that pocket.
        if let index = selectedPocketIndex, let pocket = pockets.first(where: { $0.index == index }) {
            let plan = AutoAimSolver.plan(
                striker: striker, coins: coins, targetCoinID: target.id, pocket: pocket, pockets: pockets
            )
            if let angle = plan.aimAngle { aimAngle = GeometryMath.normalizeAngle(angle) }
            lastAutoAimIssue = plan.issue
            return
        }

        // Otherwise score every pocket and use the best feasible one.
        var bestFeasible: (pocket: Pocket, plan: AutoAimResult, score: Double)?
        var bestAttempt: (plan: AutoAimResult, cut: Double)?
        for pocket in pockets {
            let plan = AutoAimSolver.plan(
                striker: striker, coins: coins, targetCoinID: target.id, pocket: pocket, pockets: pockets
            )
            let cut = plan.cutAngleDegrees ?? 180
            if plan.isFeasible {
                let minCut: Double = 90
                let cutScore = cos(GeometryMath.radians(fromDegrees: min(cut, minCut)))
                let maxRatio: Double = 1
                let distanceScore = 1 - min(maxRatio, target.position.distance(to: pocket.center) / (BoardMetrics.size * 0.7))
                let score = 0.7 * cutScore + 0.3 * distanceScore
                if bestFeasible == nil || score > bestFeasible!.score {
                    bestFeasible = (pocket, plan, score)
                }
            }
            if bestAttempt == nil || cut < bestAttempt!.cut {
                bestAttempt = (plan, cut)
            }
        }

        if let bestFeasible, let angle = bestFeasible.plan.aimAngle {
            selectedPocketIndex = bestFeasible.pocket.index
            aimAngle = GeometryMath.normalizeAngle(angle)
            lastAutoAimIssue = nil
        } else if let bestAttempt {
            if let angle = bestAttempt.plan.aimAngle { aimAngle = GeometryMath.normalizeAngle(angle) }
            lastAutoAimIssue = bestAttempt.plan.issue ?? .solverMismatch
        } else {
            lastAutoAimIssue = .solverMismatch
        }
    }

    /// Applies a recommendation from `AutoCoach`.
    func applyRecommendation(_ recommendation: ShotRecommendation) {
        selectedTargetID = recommendation.coinID
        selectedPocketIndex = recommendation.pocketIndex
        aimAngle = GeometryMath.normalizeAngle(recommendation.aimAngle)
        lastAutoAimIssue = recommendation.autoAim.issue
        Haptics.success()
    }

    /// Finds and applies the single best pot on the board. Returns `nil` when no pot exists.
    @discardableResult
    func planBestShot(settings: AimSettings, withHaptics: Bool = true) -> ShotRecommendation? {
        guard let striker else { return nil }
        let recommendations = AutoCoach.recommend(
            striker: striker,
            coins: coins,
            pockets: settings.pockets,
            limit: 1,
            previousCoinID: selectedTargetID,
            previousPocketIndex: selectedPocketIndex
        )
        guard let best = recommendations.first else {
            lastAutoAimIssue = coins.isEmpty ? nil : .solverMismatch
            return nil
        }
        selectedTargetID = best.coinID
        selectedPocketIndex = best.pocketIndex
        aimAngle = GeometryMath.normalizeAngle(best.aimAngle)
        lastAutoAimIssue = nil
        if withHaptics { Haptics.success() }
        return best
    }

    /// Ranked pot suggestions for the "Best shot" sheet.
    func recommendations(settings: AimSettings, limit: Int = 5) -> [ShotRecommendation] {
        guard let striker else { return [] }
        return AutoCoach.recommend(
            striker: striker,
            coins: coins,
            pockets: settings.pockets,
            limit: limit,
            previousCoinID: selectedTargetID,
            previousPocketIndex: selectedPocketIndex
        )
    }

    // MARK: - Piece editing

    /// Moves a piece to a board position, clamping it inside the cushions.
    func movePiece(_ id: UUID, toBoard point: Vec2) {
        guard let index = pieces.firstIndex(where: { $0.id == id }), point.isFinite else { return }
        var piece = pieces[index]
        piece.position = point
        piece.clampToBoard()
        pieces[index] = piece
    }

    /// Adds a coin near `position` without overlapping existing pieces.
    @discardableResult
    func addCoin(kind: PieceKind, near position: Vec2? = nil, settings: AimSettings, radius: Double = BoardMetrics.defaultCoinRadius) -> CarromPiece {
        let placed = BoardLayouts.makeCoin(
            kind: kind == .striker ? .white : kind,
            near: position ?? Vec2(500, 500),
            existing: pieces,
            radius: GeometryMath.clamp(radius, BoardMetrics.minCoinRadius, BoardMetrics.maxCoinRadius)
        )
        pieces.append(placed)
        lastAutoAimIssue = nil
        return placed
    }

    /// Removes a coin (the striker cannot be removed; use `resetStrikerPosition`).
    func removePiece(_ id: UUID) {
        guard let piece = piece(withID: id), piece.kind != .striker else { return }
        pieces.removeAll { $0.id == id }
        if selectedTargetID == id {
            selectedTargetID = nil
            lastAutoAimIssue = nil
        }
    }

    /// Changes a coin's colour/kind. Coins cannot be converted into strikers or vice versa.
    func changeKind(_ id: UUID, to kind: PieceKind) {
        guard kind != .striker,
              let index = pieces.firstIndex(where: { $0.id == id }),
              pieces[index].kind != .striker else { return }
        pieces[index].kind = kind
    }

    /// Moves the striker back to the middle of the lower baseline.
    func resetStrikerPosition() {
        guard let index = pieces.firstIndex(where: { $0.kind == .striker }) else { return }
        pieces[index].position = Vec2(BoardMetrics.center.x, BoardMetrics.baselineY)
        pieces[index].clampToBoard()
    }

    /// Replaces every piece with the standard flower arrangement (19 coins + striker).
    func loadStandardArrangement() {
        pieces = BoardLayouts.standard()
        selectedTargetID = nil
        selectedPocketIndex = nil
        lastAutoAimIssue = nil
    }

    /// Ensures exactly one striker exists, adding one on the baseline when missing.
    func ensureStriker() {
        let strikers = pieces.filter { $0.kind == .striker }
        if strikers.isEmpty {
            var striker = CarromPiece(
                kind: .striker,
                position: Vec2(BoardMetrics.center.x, BoardMetrics.baselineY),
                radius: BoardMetrics.defaultStrikerRadius
            )
            striker.clampToBoard()
            pieces.append(striker)
        } else if strikers.count > 1 {
            let keeper = strikers[0]
            pieces = coins + [keeper]
        }
    }

    // MARK: - Loading images

    /// Loads a new screenshot, resets all state and runs automatic detection.
    func loadImage(_ image: UIImage, source: String, settings: AimSettings) {
        let normalized = ImageUtilities.normalized(image)
        let size = ImageUtilities.pixelSize(of: normalized)
        guard size.width > 0, size.height > 0 else {
            statusMessage = "That image could not be read. Please try another screenshot."
            return
        }

        detectionToken = UUID()
        sourceImage = normalized
        sourceImageSize = size
        sourceLabel = source
        quad = nil
        rectifiedImage = nil
        pieces = []
        selectedTargetID = nil
        selectedPocketIndex = nil
        aimAngle = -Double.pi / 2
        lastAutoAimIssue = nil
        detectionWarnings = []
        boardDetectionSource = "Detecting…"
        pieceDetectionSummary = "Detecting…"
        viewMode = .board
        startDetection(on: normalized, size: size, settings: settings)
    }

    /// Loads the bundled synthetic demo board with a known, ready-to-play layout.
    func loadDemoBoard(settings: AimSettings) {
        let demo = DemoBoardRenderer.makeDemoBoard()
        let size = ImageUtilities.pixelSize(of: demo.image)
        let scale = Double(size.width) / Double(DemoBoardRenderer.canvasSide)
        let scaledQuad = BoardQuad(
            topLeft: demo.quad.topLeft * scale,
            topRight: demo.quad.topRight * scale,
            bottomRight: demo.quad.bottomRight * scale,
            bottomLeft: demo.quad.bottomLeft * scale
        )

        detectionToken = UUID()
        sourceImage = demo.image
        sourceImageSize = size
        sourceLabel = "Demo board"
        quad = scaledQuad
        rebuildRectified()
        pieces = demo.pieces.map { $0.clampedToBoard() }
        selectedTargetID = nil
        selectedPocketIndex = nil
        aimAngle = -Double.pi / 2
        lastAutoAimIssue = nil
        detectionWarnings = []
        boardDetectionSource = "Built-in demo board"
        pieceDetectionSummary = "\(demo.pieces.filter { $0.kind != .striker }.count) coins · 1 striker"
        statusMessage = nil
        isDetecting = false
        viewMode = .board
        ensureStriker()
        _ = planBestShot(settings: settings, withHaptics: false)
    }

    /// Re-runs automatic board and piece detection on the currently loaded image.
    func redetect(settings: AimSettings) {
        guard let sourceImage, sourceImageSize.width > 0 else { return }
        detectionToken = UUID()
        boardDetectionSource = "Detecting…"
        pieceDetectionSummary = "Detecting…"
        startDetection(on: sourceImage, size: sourceImageSize, settings: settings)
    }

    private func startDetection(on image: UIImage, size: CGSize, settings: AimSettings) {
        let token = detectionToken
        isDetecting = true
        statusMessage = "Analysing screenshot…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = DetectionService.detect(image: image)
            DispatchQueue.main.async {
                guard let self, self.detectionToken == token else { return }
                self.applyDetection(result, imageSize: size, settings: settings)
            }
        }
    }

    private func applyDetection(_ result: DetectionResult, imageSize: CGSize, settings: AimSettings) {
        isDetecting = false
        var warnings = result.warnings

        // 1. Board quad (fall back to a centred square).
        let sizeVec = Vec2(Double(imageSize.width), Double(imageSize.height))
        let chosenQuad = result.quad ?? BoardQuad.defaultQuad(imageSize: sizeVec, coverage: 0.86)
        if result.quad == nil {
            warnings.insert("Board outline not detected — using a centred square. Fine-tune it in Board Calibration.", at: 0)
        }
        quad = chosenQuad
        boardDetectionSource = result.quad == nil ? "Default square (auto-detect missed)" : result.boardSource
        rebuildRectified()

        // 2. Pieces: exactly one striker, sensible coin count.
        var detectedCoins = result.pieces.filter { $0.kind != .striker }.map { $0.clampedToBoard() }
        var detectedStriker = result.pieces.first { $0.kind == .striker }.map { $0.clampedToBoard() }

        let maxCoins = 19
        if detectedCoins.count > maxCoins {
            warnings.append("Detected \(detectedCoins.count) coin candidates — keeping the \(maxCoins) strongest.")
            detectedCoins = Array(detectedCoins.prefix(maxCoins))
        }
        if detectedStriker == nil {
            var striker = CarromPiece(
                kind: .striker,
                position: Vec2(BoardMetrics.center.x, BoardMetrics.baselineY),
                radius: BoardMetrics.defaultStrikerRadius
            )
            striker.clampToBoard()
            detectedStriker = striker
            warnings.append("Striker not detected — placed on the baseline. Drag it onto the real striker.")
        }
        let striker = detectedStriker ?? CarromPiece(kind: .striker, position: Vec2(500, 850), radius: BoardMetrics.defaultStrikerRadius)

        pieces = detectedCoins + [striker]
        selectedTargetID = nil
        selectedPocketIndex = nil
        aimAngle = -Double.pi / 2
        lastAutoAimIssue = nil
        detectionWarnings = warnings

        let coinCount = detectedCoins.count
        let strikerNote = result.pieces.contains { $0.kind == .striker } ? "1 striker" : "striker added manually"
        pieceDetectionSummary = coinCount == 0 ? "No coins detected" : "\(coinCount) coin\(coinCount == 1 ? "" : "s") · \(strikerNote)"

        if coinCount == 0 {
            statusMessage = "No coins found automatically. Add them in Edit pieces or import a clearer screenshot."
        } else {
            statusMessage = nil
            _ = planBestShot(settings: settings, withHaptics: false)
        }
    }

    // MARK: - Calibration

    /// Applies manually adjusted corners. Existing pieces are reprojected so they stay glued to
    /// the same spots in the screenshot while board coordinates are re-based.
    func applyCalibration(_ newQuad: BoardQuad, settings: AimSettings) {
        guard newQuad.isFinite, newQuad.isConvex, newQuad.shortestEdge > 12 else {
            statusMessage = "Those corners overlap or collapse. Move them apart."
            return
        }
        let oldGeometry = originalGeometry
        quad = newQuad
        boardDetectionSource = "Manual calibration"
        rebuildRectified()

        if let oldGeometry, let newGeometry = originalGeometry, !pieces.isEmpty {
            pieces = pieces.map { piece in
                var copy = piece
                let imagePoint = oldGeometry.imagePoint(fromBoard: piece.position)
                copy.position = newGeometry.boardPoint(fromImage: imagePoint)
                copy.clampToBoard()
                return copy
            }
        }
        if selectedTargetID != nil {
            snapAim(settings: settings)
        } else {
            lastAutoAimIssue = nil
        }
        statusMessage = "Calibration applied"
    }

    /// Runs board detection only (used by the calibration screen's auto-detect button).
    func redetectBoard(completion: @escaping (Bool) -> Void) {
        guard let sourceImage, sourceImageSize.width > 0 else {
            completion(false)
            return
        }
        let token = detectionToken
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = DetectionService.detectBoard(in: sourceImage)
            DispatchQueue.main.async {
                guard let self, self.detectionToken == token else { return }
                if let detected = result.quad {
                    // Pieces were found against the old quad; reproject them onto the new one.
                    let oldGeometry = self.originalGeometry
                    self.quad = detected
                    self.boardDetectionSource = result.source
                    self.rebuildRectified()
                    if let oldGeometry, let newGeometry = self.originalGeometry, !self.pieces.isEmpty {
                        self.pieces = self.pieces.map { piece in
                            var copy = piece
                            copy.position = newGeometry.boardPoint(fromImage: oldGeometry.imagePoint(fromBoard: piece.position))
                            copy.clampToBoard()
                            return copy
                        }
                    }
                    completion(true)
                } else {
                    completion(false)
                }
            }
        }
    }

    private func rebuildRectified() {
        guard let sourceImage, let quad else {
            rectifiedImage = nil
            return
        }
        rectifiedImage = BoardRectifier.rectify(image: sourceImage, quad: quad)
        if rectifiedImage == nil && viewMode == .board {
            viewMode = .original
        }
    }

    // MARK: - Reset

    /// Clears the loaded board and all aiming state.
    func resetAll() {
        detectionToken = UUID()
        sourceImage = nil
        sourceImageSize = .zero
        rectifiedImage = nil
        quad = nil
        sourceLabel = "No image"
        pieces = []
        selectedTargetID = nil
        selectedPocketIndex = nil
        aimAngle = -Double.pi / 2
        lastAutoAimIssue = nil
        viewMode = .board
        isDetecting = false
        statusMessage = nil
        boardDetectionSource = "Not detected"
        pieceDetectionSummary = "No pieces yet"
        detectionWarnings = []
    }
}
