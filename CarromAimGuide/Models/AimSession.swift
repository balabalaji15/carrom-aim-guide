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
    /// Non-nil while the magnetic alignment assist is holding the aim on a feasible pot.
    @Published private(set) var alignmentLock: AlignmentSnap?

    // MARK: View mode

    @Published var viewMode: BoardViewMode = .board

    // MARK: Detection status

    @Published private(set) var isDetecting = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var boardDetectionSource: String = "Not detected"
    @Published private(set) var pieceDetectionSummary: String = "No pieces yet"
    @Published private(set) var detectionWarnings: [String] = []

    // MARK: Playable simulation (Demo Board)

    @Published private(set) var isDemoBoard = false
    @Published private(set) var isSimulating = false
    @Published var shotPower: Double = 0.72
    @Published private(set) var pottedWhiteCount = 0
    @Published private(set) var pottedBlackCount = 0
    @Published private(set) var pottedQueenCount = 0
    @Published private(set) var lastPlayMessage: String?

    private var demoInitialPieces: [CarromPiece] = []
    private var simTimer: Timer?
    private var simState: [SimulatedPiece] = []
    private var simLastTimestamp: CFTimeInterval = 0
    private var simStrikerFoul = false
    private var simShotPottedCount = 0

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
        alignmentLock = nil
        lastAutoAimIssue = nil
    }

    /// Rotates the aim by `deltaRadians` scaled by the user's sensitivity setting.
    /// When alignment assist is enabled, the aim magnetically locks onto a nearby feasible pot.
    func rotateAim(by deltaRadians: Double, settings: AimSettings) {
        guard striker != nil, deltaRadians.isFinite else { return }
        aimAngle = GeometryMath.normalizeAngle(aimAngle + deltaRadians * settings.sensitivity)
        lastAutoAimIssue = nil
        if settings.alignmentAssistEnabled {
            applyAlignmentAssist(settings: settings)
        } else {
            alignmentLock = nil
        }
    }

    /// Snaps the current aim to the nearest feasible pot within the configured snap window.
    /// - Returns: `true` when the lock target changed (or was newly acquired).
    @discardableResult
    func applyAlignmentAssist(settings: AimSettings) -> Bool {
        guard settings.alignmentAssistEnabled, let striker else {
            alignmentLock = nil
            return false
        }
        let previous = alignmentLock
        guard let snap = AlignmentAssist.nearestSnap(
            striker: striker,
            coins: coins,
            pockets: settings.pockets,
            currentAimAngle: aimAngle,
            selectedCoinID: selectedTargetID,
            selectedPocketIndex: selectedPocketIndex,
            lockedCoinID: alignmentLock?.coinID,
            lockedPocketIndex: alignmentLock?.pocketIndex,
            thresholdDegrees: settings.alignmentSnapDegrees
        ) else {
            alignmentLock = nil
            return previous != nil
        }
        let changed = previous?.coinID != snap.coinID || previous?.pocketIndex != snap.pocketIndex
        alignmentLock = snap
        aimAngle = snap.aimAngle
        selectedTargetID = snap.coinID
        selectedPocketIndex = snap.pocketIndex
        lastAutoAimIssue = nil
        return changed
    }

    func nudgeAim(degrees: Double) {
        guard striker != nil else { return }
        setAimAngle(aimAngle + GeometryMath.radians(fromDegrees: degrees))
    }

    /// Toggles a coin as the target. Selecting a coin also snaps the aim to the best pot plan.
    func selectTarget(_ id: UUID?, settings: AimSettings) {
        alignmentLock = nil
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
        alignmentLock = nil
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
        alignmentLock = nil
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
        alignmentLock = nil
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
        alignmentLock = nil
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
        alignmentLock = nil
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
        alignmentLock = nil
        pieces.append(placed)
        lastAutoAimIssue = nil
        return placed
    }

    /// Removes a coin (the striker cannot be removed; use `resetStrikerPosition`).
    func removePiece(_ id: UUID) {
        alignmentLock = nil
        guard let piece = piece(withID: id), piece.kind != .striker else { return }
        pieces.removeAll { $0.id == id }
        if selectedTargetID == id {
            selectedTargetID = nil
            lastAutoAimIssue = nil
        }
    }

    /// Changes a coin's colour/kind. Coins cannot be converted into strikers or vice versa.
    func changeKind(_ id: UUID, to kind: PieceKind) {
        alignmentLock = nil
        guard kind != .striker,
              let index = pieces.firstIndex(where: { $0.id == id }),
              pieces[index].kind != .striker else { return }
        pieces[index].kind = kind
    }

    /// Moves the striker back to the middle of the lower baseline.
    func resetStrikerPosition() {
        alignmentLock = nil
        guard let index = pieces.firstIndex(where: { $0.kind == .striker }) else { return }
        pieces[index].position = Vec2(BoardMetrics.center.x, BoardMetrics.baselineY)
        pieces[index].clampToBoard()
    }

    /// Replaces every piece with the standard flower arrangement (19 coins + striker).
    func loadStandardArrangement() {
        alignmentLock = nil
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
        stopSimulation()
        let normalized = ImageUtilities.normalized(image)
        let size = ImageUtilities.pixelSize(of: normalized)
        guard size.width > 0, size.height > 0 else {
            statusMessage = "That image could not be read. Please try another screenshot."
            return
        }

        detectionToken = UUID()
        isDemoBoard = false
        demoInitialPieces = []
        pottedWhiteCount = 0
        pottedBlackCount = 0
        pottedQueenCount = 0
        lastPlayMessage = nil
        sourceImage = normalized
        sourceImageSize = size
        sourceLabel = source
        quad = nil
        rectifiedImage = nil
        pieces = []
        selectedTargetID = nil
        selectedPocketIndex = nil
        aimAngle = -Double.pi / 2
        alignmentLock = nil
        lastAutoAimIssue = nil
        detectionWarnings = []
        boardDetectionSource = "Detecting…"
        pieceDetectionSummary = "Detecting…"
        viewMode = .board
        startDetection(on: normalized, size: size, settings: settings)
    }

    /// Loads the bundled synthetic demo board with a clean background so pieces animate smoothly.
    func loadDemoBoard(settings: AimSettings) {
        stopSimulation()
        let demo = DemoBoardRenderer.makeDemoBoard(includePieces: false)
        let size = ImageUtilities.pixelSize(of: demo.image)
        let scale = Double(size.width) / Double(DemoBoardRenderer.canvasSide)
        let scaledQuad = BoardQuad(
            topLeft: demo.quad.topLeft * scale,
            topRight: demo.quad.topRight * scale,
            bottomRight: demo.quad.bottomRight * scale,
            bottomLeft: demo.quad.bottomLeft * scale
        )

        detectionToken = UUID()
        isDemoBoard = true
        demoInitialPieces = demo.pieces.map { $0.clampedToBoard() }
        pottedWhiteCount = 0
        pottedBlackCount = 0
        pottedQueenCount = 0
        lastPlayMessage = "Aim at any coin (or the Queen cluster) and tap Shoot to play!"
        sourceImage = demo.image
        sourceImageSize = size
        sourceLabel = "Demo board"
        quad = scaledQuad
        rebuildRectified()
        pieces = demoInitialPieces
        selectedTargetID = nil
        selectedPocketIndex = nil
        aimAngle = -Double.pi / 2
        alignmentLock = nil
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

    // MARK: - Playable Demo Board actions

    func shoot(settings: AimSettings) {
        guard isDemoBoard, !isSimulating, striker != nil else { return }
        alignmentLock = nil
        stopSimulation()
        simState = BoardSimulator.initialState(pieces: pieces, aimAngle: aimAngle, power: shotPower)
        simLastTimestamp = ProcessInfo.processInfo.systemUptime
        simStrikerFoul = false
        simShotPottedCount = 0
        isSimulating = true
        lastPlayMessage = "Shot in motion…"
        Haptics.tap()

        let pockets = settings.pockets
        simTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let dt = max(1.0 / 120.0, min(0.04, now - self.simLastTimestamp))
            self.simLastTimestamp = now

            let result = BoardSimulator.step(state: self.simState, dt: dt, pockets: pockets)
            self.simState = result.pieces
            self.pieces = result.pieces.map(\.piece)

            if !result.pottedCoins.isEmpty {
                for coin in result.pottedCoins {
                    self.simShotPottedCount += 1
                    switch coin.kind {
                    case .white: self.pottedWhiteCount += 1
                    case .black: self.pottedBlackCount += 1
                    case .queen: self.pottedQueenCount += 1
                    case .striker: break
                    }
                    if self.selectedTargetID == coin.id {
                        self.selectedTargetID = nil
                    }
                }
                Haptics.success()
            }

            if result.strikerPotted {
                self.simStrikerFoul = true
                Haptics.warning()
            }

            if !result.isMoving {
                self.finishSimulation(settings: settings)
            }
        }
    }

    private func finishSimulation(settings: AimSettings) {
        stopSimulation()
        // Restore striker to baseline if it fouled or went missing.
        if simStrikerFoul || striker == nil {
            let restored = CarromPiece(
                kind: .striker,
                position: Vec2(BoardMetrics.center.x, BoardMetrics.baselineY),
                radius: BoardMetrics.defaultStrikerRadius
            ).clampedToBoard()
            pieces.removeAll { $0.kind == .striker }
            pieces.append(restored)
        }
        let remainingCoins = coins.count
        pieceDetectionSummary = remainingCoins == 0
            ? "Board cleared!"
            : "\(remainingCoins) coin\(remainingCoins == 1 ? "" : "s") · 1 striker"

        if remainingCoins == 0 {
            lastPlayMessage = "Board cleared! Tap Reset to rack a fresh game."
        } else if simStrikerFoul {
            lastPlayMessage = "Striker pocketed (foul) — striker returned to baseline."
        } else if simShotPottedCount > 0 {
            lastPlayMessage = "Nice shot! Potted \(simShotPottedCount) coin\(simShotPottedCount == 1 ? "" : "s")."
        } else {
            lastPlayMessage = "Ready for your next shot."
        }
    }

    func stopSimulation() {
        simTimer?.invalidate()
        simTimer = nil
        isSimulating = false
        simState = []
    }

    func resetDemoBoard(settings: AimSettings) {
        guard isDemoBoard else { return }
        loadDemoBoard(settings: settings)
    }

    /// Re-runs automatic board and piece detection on the currently loaded image.
    func redetect(settings: AimSettings) {
        guard let sourceImage, sourceImageSize.width > 0 else { return }
        alignmentLock = nil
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
        alignmentLock = nil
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
        alignmentLock = nil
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
        stopSimulation()
        detectionToken = UUID()
        isDemoBoard = false
        demoInitialPieces = []
        pottedWhiteCount = 0
        pottedBlackCount = 0
        pottedQueenCount = 0
        lastPlayMessage = nil
        sourceImage = nil
        sourceImageSize = .zero
        rectifiedImage = nil
        quad = nil
        sourceLabel = "No image"
        pieces = []
        selectedTargetID = nil
        selectedPocketIndex = nil
        aimAngle = -Double.pi / 2
        alignmentLock = nil
        lastAutoAimIssue = nil
        viewMode = .board
        isDetecting = false
        statusMessage = nil
        boardDetectionSource = "Not detected"
        pieceDetectionSummary = "No pieces yet"
        detectionWarnings = []
    }
}
