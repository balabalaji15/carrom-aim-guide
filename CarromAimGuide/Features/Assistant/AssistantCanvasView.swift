import SwiftUI
import CarromEngine

/// The interactive board canvas used in the Aim Assistant.
///
/// One unified drag gesture handles every interaction:
/// - drag the glowing handle (or empty board space) to rotate the aim, scaled by sensitivity;
/// - drag a piece to reposition it (positions clamp inside the cushions);
/// - tap a coin to toggle it as the target (which also snaps to the best pot plan);
/// - tap a pocket to toggle it as the destination pocket.
struct AssistantCanvasView: View {
    @EnvironmentObject private var session: AimSession
    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var dragMode: DragMode = .none
    @State private var lastRawAngle: Double = 0
    @State private var hasLastRawAngle = false
    @State private var touchMoved = false

    private enum DragMode: Equatable {
        case none
        case aim
        case pendingPiece(UUID)
        case movePiece(UUID)
        case pendingPocket(Int)
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = ImageLayout(imageSize: session.presentedImageSize, in: proxy.size)
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.black)

                if let image = session.presentedImage, !layout.isDegenerate {
                    let plan = makePlan(layout: layout)
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: layout.imageRect.width, height: layout.imageRect.height)
                        .position(x: layout.imageRect.midX, y: layout.imageRect.midY)

                    Canvas { context, _ in
                        // Draw dynamic pieces when on the playable Demo Board so they animate smoothly.
                        if session.isDemoBoard, let geometry = session.presentedGeometry {
                            drawLivePieces(
                                in: &context,
                                pieces: session.pieces,
                                geometry: geometry,
                                scale: layout.viewScale,
                                offset: layout.imageRect.origin
                            )
                        }
                        if !session.isSimulating {
                            plan.draw(
                                in: &context,
                                settings: settingsStore.settings,
                                scale: layout.viewScale,
                                offset: layout.imageRect.origin
                            )
                        }
                    }
                    .allowsHitTesting(false)

                    if !session.isSimulating {
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(dragGesture(layout: layout))
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "photo")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        Text("No image loaded")
                            .font(Theme.headline(14))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Theme.strokeStrong, lineWidth: 1)
            )
        }
    }

    // MARK: - Plan

    private func makePlan(layout: ImageLayout) -> GuidePlan {
        guard let geometry = session.presentedGeometry, !layout.isDegenerate, layout.viewScale > 0 else {
            return GuidePlan()
        }
        let settings = settingsStore.settings
        let input = GuideInput(
            geometry: geometry,
            striker: session.striker,
            coins: session.coins,
            targetCoinID: session.selectedTargetID,
            selectedPocketIndex: session.selectedPocketIndex,
            aimAngle: session.aimAngle,
            solution: session.solution(settings: settings),
            settings: settings,
            isAlignmentLocked: session.alignmentLock != nil
        )
        return AimGuideBuilder.build(input, unit: 1 / layout.viewScale)
    }

    // MARK: - Gesture

    private func dragGesture(layout: ImageLayout) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard let geometry = session.presentedGeometry,
                      let striker = session.striker,
                      !layout.isDegenerate else { return }
                let settings = settingsStore.settings
                let startImage = layout.imagePoint(value.startLocation)
                let currentImage = layout.imagePoint(value.location)
                let startBoard = geometry.boardPoint(fromImage: startImage)
                let currentBoard = geometry.boardPoint(fromImage: currentImage)
                let moved = hypot(value.translation.width, value.translation.height)

                if dragMode == .none {
                    beginDrag(
                        startLocation: value.startLocation,
                        startBoard: startBoard,
                        layout: layout,
                        geometry: geometry,
                        striker: striker,
                        settings: settings
                    )
                }

                switch dragMode {
                case .none:
                    break
                case .aim:
                    let raw = angle(from: striker.position, to: currentBoard)
                    if hasLastRawAngle {
                        let delta = GeometryMath.shortestAngleDelta(from: lastRawAngle, to: raw)
                        let previousLock = session.alignmentLock
                        session.rotateAim(by: delta, settings: settings)
                        let newLock = session.alignmentLock
                        let wasLocked = previousLock != nil
                        let sameTarget = previousLock?.coinID == newLock?.coinID && previousLock?.pocketIndex == newLock?.pocketIndex
                        if newLock != nil && (!wasLocked || !sameTarget) {
                            Haptics.select()
                        } else if newLock == nil && wasLocked {
                            Haptics.tap()
                        }
                    }
                    lastRawAngle = raw
                    hasLastRawAngle = true
                case .pendingPiece(let id):
                    if moved > 6 {
                        dragMode = .movePiece(id)
                        touchMoved = true
                        session.movePiece(id, toBoard: currentBoard)
                    }
                case .movePiece(let id):
                    session.movePiece(id, toBoard: currentBoard)
                case .pendingPocket:
                    break
                }
            }
            .onEnded { _ in
                let settings = settingsStore.settings
                switch dragMode {
                case .pendingPiece(let id):
                    if !touchMoved {
                        session.selectTarget(id, settings: settings)
                        if session.selectedTargetID == nil {
                            Haptics.select()
                        } else if session.lastAutoAimIssue == nil {
                            Haptics.success()
                        } else {
                            Haptics.warning()
                        }
                    }
                case .pendingPocket(let index):
                    if !touchMoved {
                        session.selectPocket(index, settings: settings)
                        if session.lastAutoAimIssue == nil {
                            Haptics.select()
                        } else {
                            Haptics.warning()
                        }
                    }
                case .aim, .movePiece, .none:
                    break
                }
                dragMode = .none
                hasLastRawAngle = false
                touchMoved = false
            }
    }

    private func beginDrag(
        startLocation: CGPoint,
        startBoard: Vec2,
        layout: ImageLayout,
        geometry: BoardGeometry,
        striker: CarromPiece,
        settings: AimSettings
    ) {
        touchMoved = false

        // 1. The aim handle has the highest priority so it never gets lost behind a piece.
        let handleBoard = AimGuideBuilder.handleBoardPoint(striker: striker.position, aimAngle: session.aimAngle, boardSize: geometry.size)
        let handleView = layout.viewPoint(geometry.imagePoint(fromBoard: handleBoard))
        if hypot(handleView.x - startLocation.x, handleView.y - startLocation.y) <= AimGuideBuilder.handleHitRadiusPoints {
            dragMode = .aim
            lastRawAngle = angle(from: striker.position, to: startBoard)
            hasLastRawAngle = true
            Haptics.select()
            return
        }

        // 2. Pieces: nearest piece whose disc (plus a generous touch margin) contains the touch.
        let touchTolerance = 10.0
        let pieceHits = session.pieces.compactMap { piece -> (piece: CarromPiece, gap: Double)? in
            let distance = piece.position.distance(to: startBoard)
            guard distance <= piece.radius + touchTolerance else { return nil }
            return (piece, distance - piece.radius)
        }.sorted { $0.gap < $1.gap }

        if let hit = pieceHits.first {
            if hit.piece.kind == .striker {
                dragMode = .movePiece(hit.piece.id)
            } else {
                dragMode = .pendingPiece(hit.piece.id)
            }
            return
        }

        // 3. Pockets.
        if let pocket = settings.pockets.first(where: { $0.center.distance(to: startBoard) <= $0.radius + 26 }) {
            dragMode = .pendingPocket(pocket.index)
            return
        }

        // 4. Empty space: drag to rotate the aim.
        dragMode = .aim
        lastRawAngle = angle(from: striker.position, to: startBoard)
        hasLastRawAngle = true
    }

    private func drawLivePieces(
        in context: inout GraphicsContext,
        pieces: [CarromPiece],
        geometry: BoardGeometry,
        scale: CGFloat,
        offset: CGPoint
    ) {
        for piece in pieces {
            let imgCenter = geometry.imagePoint(fromBoard: piece.position)
            let imgEdge = geometry.imagePoint(fromBoard: piece.position + Vec2(piece.radius, 0))
            let radius = max(2, CGFloat(imgCenter.distance(to: imgEdge)) * scale)
            let center = CGPoint(
                x: offset.x + CGFloat(imgCenter.x) * scale,
                y: offset.y + CGFloat(imgCenter.y) * scale
            )
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

            // Soft drop shadow.
            let shadowRect = rect.offsetBy(dx: 0, dy: radius * 0.14)
            context.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.32)))

            let fill: Color
            let rim: Color
            let labelColor: Color
            switch piece.kind {
            case .white:
                fill = Color(hex: 0xF2E6CE)
                rim = Color(hex: 0xB59A72)
                labelColor = Color(hex: 0x7A633F)
            case .black:
                fill = Color(hex: 0x2A2C2F)
                rim = Color(hex: 0x0D0E10)
                labelColor = Color(hex: 0x9BA3AC)
            case .queen:
                fill = Color(hex: 0xC8392E)
                rim = Color(hex: 0x7C1B14)
                labelColor = Color(hex: 0xFFE1D6)
            case .striker:
                fill = Color(hex: 0xFBF7EE)
                rim = Color(hex: 0x7FA7D8)
                labelColor = Color(hex: 0x2A4E7C)
            }

            let disc = Path(ellipseIn: rect)
            context.fill(disc, with: .color(fill))
            context.stroke(Path(ellipseIn: rect.insetBy(dx: radius * 0.08, dy: radius * 0.08)), with: .color(rim), lineWidth: max(1.4, radius * 0.14))

            let highlight = CGRect(x: center.x - radius * 0.5, y: center.y - radius * 0.6, width: radius, height: radius * 0.72)
            context.fill(Path(ellipseIn: highlight), with: .color(Color.white.opacity(piece.kind == .black ? 0.09 : 0.18)))

            let text = Text(piece.kind.shortLabel)
                .font(.system(size: max(7, radius * 0.8), weight: .heavy, design: .rounded))
                .foregroundStyle(labelColor)
            context.draw(text, at: center, anchor: .center)
        }
    }

    private func angle(from origin: Vec2, to target: Vec2) -> Double {
        atan2(target.y - origin.y, target.x - origin.x)
    }
}
