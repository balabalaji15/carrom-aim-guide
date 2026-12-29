import SwiftUI
import CarromEngine

/// Lets the user align the four playing-surface corners to the screenshot. Pieces are
/// re-projected onto the new board mapping when the calibration is applied.
struct CalibrationView: View {
    @EnvironmentObject private var session: AimSession
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dismiss) private var dismiss

    @State private var quad: BoardQuad?
    @State private var activeCorner: Int?
    @State private var isDetecting = false
    @State private var message: String?
    @State private var isMessageError = false

    private let spaceName = "calibrationSpace"
    /// Padding around the screenshot inside the canvas, leaving room for corner handles.
    private let canvasInset: CGFloat = 20

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()

            if session.sourceImage != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        instructionsCard
                        canvasCard
                        controlsCard
                    }
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)
            } else {
                ScrollView {
                    EmptyStateCard(
                        systemImage: "viewfinder",
                        title: "Nothing to calibrate yet",
                        message: "Import a screenshot or load the demo board first. Then drag the four corners onto the playing surface.",
                        actionTitle: "Import a screenshot"
                    ) {
                        router.push(.importScreenshot)
                    }
                    .padding(Theme.pagePadding)
                }
            }
        }
        .navigationTitle("Board Calibration")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear(perform: initialiseQuadIfNeeded)
        .onChange(of: session.sourceLabel) { _, _ in
            quad = nil
            message = nil
            initialiseQuadIfNeeded()
        }
    }

    // MARK: - Derived state

    private var imageSize: CGSize {
        guard let image = session.sourceImage else { return .zero }
        return ImageUtilities.pixelSize(of: image)
    }

    private var imageSizeVec: Vec2 {
        Vec2(Double(imageSize.width), Double(imageSize.height))
    }

    private var currentQuad: BoardQuad {
        quad ?? session.quad ?? BoardQuad.defaultQuad(imageSize: imageSizeVec, coverage: 0.86)
    }

    private var geometry: BoardGeometry? {
        BoardGeometry(quad: currentQuad)
    }

    private func initialiseQuadIfNeeded() {
        guard quad == nil, session.sourceImage != nil, imageSize.width > 0 else { return }
        quad = session.quad ?? BoardQuad.defaultQuad(imageSize: imageSizeVec, coverage: 0.86)
    }

    // MARK: - Cards

    private var instructionsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ALIGN THE PLAYING SURFACE")
                .font(Theme.caption(11))
                .tracking(1.2)
                .foregroundStyle(Theme.lime)
            Text("Drag each numbered corner onto a corner of the carrom board’s inner playing area (where the pockets sit). The dashed grid and pocket rings update live so you can check the fit.")
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let message {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: isMessageError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isMessageError ? Theme.amber : Theme.mint)
                        .padding(.top, 1)
                    Text(message)
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill((isMessageError ? Theme.amber : Theme.mint).opacity(0.09)))
            }
        }
        .card(padding: 16)
    }

    private var canvasCard: some View {
        let size = imageSize
        let ratio = size.height > 0 ? size.width / size.height : 1
        let inset = canvasInset
        return GeometryReader { proxy in
            let innerWidth = proxy.size.width - inset * 2
            let innerHeight = proxy.size.height - inset * 2
            let minSide: CGFloat = 1
            let inner = CGSize(
                width: max(minSide, innerWidth),
                height: max(minSide, innerHeight)
            )
            let layout = ImageLayout(imageSize: size, in: inner)
            ZStack {
                Color.black

                if let image = session.sourceImage {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: layout.imageRect.width, height: layout.imageRect.height)
                        .position(
                            x: inset + layout.imageRect.midX,
                            y: inset + layout.imageRect.midY
                        )
                }

                Canvas { context, _ in
                    context.translateBy(x: inset, y: inset)
                    drawOverlay(in: &context, layout: layout)
                }
                .allowsHitTesting(false)

                if !layout.isDegenerate {
                    ForEach(0..<4, id: \.self) { index in
                        let point = layout.viewPoint(currentQuad.points[index])
                        cornerHandle(index: index, layout: layout)
                            .position(x: inset + point.x, y: inset + point.y)
                            .zIndex(activeCorner == index ? 10 : 1)
                    }
                }
            }
            .coordinateSpace(name: spaceName)
        }
        .aspectRatio(ratio, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.strokeStrong, lineWidth: 1))
    }

    private func cornerHandle(index: Int, layout: ImageLayout) -> some View {
        let isActive = activeCorner == index
        return ZStack {
            Circle()
                .fill(isActive ? Theme.lime : Theme.lime.opacity(0.92))
                .frame(width: isActive ? 34 : 28, height: isActive ? 34 : 28)
                .shadow(color: Theme.lime.opacity(0.55), radius: isActive ? 12 : 6)
                .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2.5))
            Text("\(index + 1)")
                .font(Theme.caption(12))
                .foregroundStyle(Theme.ink)
        }
        .frame(width: 52, height: 52)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(spaceName))
                .onChanged { value in
                    activeCorner = index
                    let padded = CGPoint(x: value.location.x - canvasInset, y: value.location.y - canvasInset)
                    updateCorner(index: index, at: padded, layout: layout)
                }
                .onEnded { _ in
                    activeCorner = nil
                }
        )
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isActive)
        .accessibilityLabel("Corner \(index + 1)")
        .accessibilityHint("Drag to align with the board corner")
    }

    // MARK: - Controls

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                SecondaryButton(title: isDetecting ? "Detecting…" : "Auto-detect", systemImage: "wand.and.stars", tint: Theme.lime, isEnabled: !isDetecting) {
                    runAutoDetect()
                }
                SecondaryButton(title: "Reset square", systemImage: "square.dashed") {
                    quad = BoardQuad.defaultQuad(imageSize: imageSizeVec, coverage: 0.86)
                    message = "Reset to a centred square. Drag the corners to fit the board."
                    isMessageError = false
                    Haptics.tap()
                }
            }

            HStack(spacing: 8) {
                InfoMiniTile(title: "EDGE RATIO", value: edgeRatioText)
                InfoMiniTile(title: "COVERAGE", value: coverageText)
                InfoMiniTile(title: "CORNERS", value: currentQuad.isConvex ? "Convex" : "Invalid")
            }

            PrimaryButton(title: "Apply calibration", systemImage: "checkmark.seal.fill") {
                applyCalibration()
            }
        }
        .card(padding: 16)
    }

    private var edgeRatioText: String {
        let longest = max(currentQuad.longestEdge, 1.0)
        return String(format: "%.2f", currentQuad.shortestEdge / longest)
    }

    private var coverageText: String {
        let area = imageSizeVec.x * imageSizeVec.y
        guard area > 0 else { return "—" }
        return String(format: "%.0f%%", min(999.0, currentQuad.area / area * 100))
    }

    // MARK: - Overlay drawing (coordinates in the padded image space, origin at inner top-left)

    private func drawOverlay(in context: inout GraphicsContext, layout: ImageLayout) {
        let q = currentQuad
        let corners = q.points.map { layout.viewPoint($0) }
        guard corners.count == 4, !layout.isDegenerate else { return }

        func viewBoard(_ point: Vec2) -> CGPoint {
            guard let geometry else { return .zero }
            return layout.viewPoint(geometry.imagePoint(fromBoard: point))
        }

        // Translucent mask outside the playing surface so the board pops.
        let imageBounds = CGRect(origin: .zero, size: layout.imageRect.size)
        var mask = Path(imageBounds)
        var cut = Path()
        cut.move(to: corners[0])
        cut.addLine(to: corners[1])
        cut.addLine(to: corners[2])
        cut.addLine(to: corners[3])
        cut.closeSubpath()
        mask.addPath(cut)
        context.fill(mask, with: .color(Color.black.opacity(0.32)), style: FillStyle(eoFill: true))

        // Quad outline.
        context.stroke(
            cut,
            with: .color(Theme.lime),
            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
        )

        // Dashed 4 × 4 grid mapped through the homography.
        if let geometry {
            let steps = 4
            var grid = Path()
            for step in 1..<steps {
                let t = Double(step) / Double(steps) * geometry.size
                let top = layout.viewPoint(geometry.imagePoint(fromBoard: Vec2(t, 0)))
                let bottom = layout.viewPoint(geometry.imagePoint(fromBoard: Vec2(t, geometry.size)))
                let left = layout.viewPoint(geometry.imagePoint(fromBoard: Vec2(0, t)))
                let right = layout.viewPoint(geometry.imagePoint(fromBoard: Vec2(geometry.size, t)))
                grid.move(to: top)
                grid.addLine(to: bottom)
                grid.move(to: left)
                grid.addLine(to: right)
            }
            context.stroke(
                grid,
                with: .color(Color.white.opacity(0.28)),
                style: StrokeStyle(lineWidth: 1, dash: [4, 5])
            )

            // Pocket previews.
            for pocket in settingsStore.settings.pockets {
                let center = viewBoard(pocket.center)
                let edge = viewBoard(pocket.center + Vec2(pocket.radius, 0))
                let minRadius: CGFloat = 3
                let radius = max(minRadius, hypot(edge.x - center.x, edge.y - center.y))
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(Theme.cyan.opacity(0.22)))
                context.stroke(Path(ellipseIn: rect), with: .color(Theme.cyan.opacity(0.9)), lineWidth: 1.5)
            }

            // Centre cross.
            let center = viewBoard(BoardMetrics.center)
            var cross = Path()
            cross.move(to: CGPoint(x: center.x - 7, y: center.y))
            cross.addLine(to: CGPoint(x: center.x + 7, y: center.y))
            cross.move(to: CGPoint(x: center.x, y: center.y - 7))
            cross.addLine(to: CGPoint(x: center.x, y: center.y + 7))
            context.stroke(cross, with: .color(Color.white.opacity(0.75)), lineWidth: 1.5)
        }
    }

    // MARK: - Corner dragging

    /// `location` is in padded image space (the canvas with `canvasInset` removed).
    private func updateCorner(index: Int, at location: CGPoint, layout: ImageLayout) {
        guard index >= 0, index < 4, imageSize.width > 0, imageSize.height > 0, !layout.isDegenerate else { return }
        let imagePoint = layout.imagePoint(location)
        let clamped = Vec2(
            GeometryMath.clamp(imagePoint.x, 0, Double(imageSize.width)),
            GeometryMath.clamp(imagePoint.y, 0, Double(imageSize.height))
        )
        var points = currentQuad.points
        points[index] = clamped
        let candidate = BoardQuad(
            topLeft: points[0],
            topRight: points[1],
            bottomRight: points[2],
            bottomLeft: points[3]
        )
        // Keep the quad convex and non-degenerate; if a drag would fold it, keep the previous shape.
        guard candidate.isConvex, candidate.shortestEdge > 16 else { return }
        quad = candidate
        message = nil
        isMessageError = false
    }

    // MARK: - Auto-detect & apply

    private func runAutoDetect() {
        guard let image = session.sourceImage, !isDetecting else { return }
        isDetecting = true
        message = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = DetectionService.detectBoard(in: image)
            DispatchQueue.main.async {
                isDetecting = false
                if let detected = result.quad {
                    quad = detected
                    message = "Outline found with \(result.source). Fine-tune the corners if needed."
                    isMessageError = false
                    Haptics.success()
                } else {
                    message = "No board outline found. Drag the corners manually or reset to a square."
                    isMessageError = true
                    Haptics.warning()
                }
            }
        }
    }

    private func applyCalibration() {
        let candidate = currentQuad
        guard candidate.isConvex, candidate.isFinite, candidate.shortestEdge > 16 else {
            message = "Those corners overlap or collapse. Spread them out before applying."
            isMessageError = true
            Haptics.warning()
            return
        }
        session.applyCalibration(candidate, settings: settingsStore.settings)
        Haptics.success()
        dismiss()
    }
}
