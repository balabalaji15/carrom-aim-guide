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
                        plan.draw(
                            in: &context,
                            settings: settingsStore.settings,
                            scale: layout.viewScale,
                            offset: layout.imageRect.origin
                        )
                    }
                    .allowsHitTesting(false)

                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(dragGesture(layout: layout))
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
            settings: settings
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
                        session.rotateAim(by: delta, settings: settings)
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

    private func angle(from origin: Vec2, to target: Vec2) -> Double {
        atan2(target.y - origin.y, target.x - origin.x)
    }
}
