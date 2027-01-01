import SwiftUI
import CarromEngine

/// The main aiming workspace: interactive board canvas, shot verdict, fine aim controls and
/// shortcuts into piece editing, calibration and the best-shot planner.
struct AimAssistantView: View {
    @EnvironmentObject private var session: AimSession
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var router: AppRouter

    @State private var showBestShot = false
    @State private var showPieceEditor = false

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()

            if session.sourceImage == nil {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        boardCard
                        if session.hasBoard {
                            verdictCard
                            if session.isDemoBoard {
                                playDemoCard
                            }
                            if let issue = session.lastAutoAimIssue {
                                issueCard(issue)
                            }
                            aimControlsCard
                            quickActionsCard
                            if !session.detectionWarnings.isEmpty && session.isDetecting == false {
                                warningsCard
                            }
                        } else {
                            noBoardCard
                        }
                    }
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.top, 6)
                    .padding(.bottom, 44)
                }
                .scrollIndicators(.hidden)
            }
        }
        .navigationTitle("Aim Assistant")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if session.sourceImage != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showPieceEditor = true
                    } label: {
                        Label("Edit pieces", systemImage: "slider.horizontal.3")
                            .font(Theme.caption(13))
                            .foregroundStyle(Theme.lime)
                    }
                    .accessibilityLabel("Edit pieces")
                }
            }
        }
        .sheet(isPresented: $showBestShot) {
            BestShotSheet()
                .environmentObject(session)
                .environmentObject(settingsStore)
        }
        .sheet(isPresented: $showPieceEditor) {
            PieceEditorSheet()
                .environmentObject(session)
                .environmentObject(settingsStore)
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 16) {
                EmptyStateCard(
                    systemImage: "scope",
                    title: "No board loaded",
                    message: "Import a Carrom Pool screenshot or try the demo board to start planning shots.",
                    actionTitle: "Import a screenshot"
                ) {
                    router.push(.importScreenshot)
                }
                SecondaryButton(title: "Try demo board", systemImage: "sparkles") {
                    session.loadDemoBoard(settings: settingsStore.settings)
                    Haptics.success()
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 24)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Board card

    private var boardCard: some View {
        VStack(spacing: 10) {
            if session.presentedImage != nil {
                let size = session.presentedImageSize
                let ratio = size.width > 0 && size.height > 0 ? size.width / size.height : 1
                AssistantCanvasView()
                    .aspectRatio(ratio, contentMode: .fit)
                    .frame(maxWidth: .infinity)
            }

            HStack(spacing: 8) {
                if session.canShowBoardMode {
                    viewModePicker
                } else {
                    Badge(text: "Screenshot view", tint: Theme.textSecondary)
                }
                Spacer(minLength: 8)
                if session.isDetecting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small).tint(Theme.lime)
                        Text("Analysing…")
                            .font(Theme.caption(11))
                            .foregroundStyle(Theme.lime)
                    }
                } else {
                    Badge(
                        text: session.pieceDetectionSummary,
                        tint: Theme.textSecondary,
                        systemImage: "circle.grid.3x3.fill"
                    )
                }
            }
            .padding(.horizontal, 2)

            if let status = session.statusMessage, !session.isDetecting {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.blue)
                    Text(status)
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.blue.opacity(0.09)))
            }
        }
    }

    private var viewModePicker: some View {
        HStack(spacing: 4) {
            ForEach(BoardViewMode.allCases) { mode in
                let selected = session.viewMode == mode
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        session.viewMode = mode
                    }
                    Haptics.select()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode == .board ? "square.grid.2x2" : "photo")
                            .font(.system(size: 10, weight: .bold))
                        Text(mode.title)
                            .font(Theme.caption(11))
                    }
                    .foregroundStyle(selected ? Theme.ink : Theme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(selected ? Theme.lime : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Theme.surface))
        .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 1))
    }

    private var noBoardCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Board outline needed")
                .font(Theme.headline(17))
                .foregroundStyle(Theme.textPrimary)
            Text("The playing surface could not be mapped yet. Align the four corners so aim lines and pocket predictions land in the right place.")
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                SecondaryButton(title: "Calibrate board", systemImage: "viewfinder") {
                    router.push(.calibration)
                }
                SecondaryButton(title: "Re-detect", systemImage: "arrow.clockwise") {
                    session.redetect(settings: settingsStore.settings)
                }
            }
        }
        .card(padding: 18)
    }

    // MARK: - Verdict

    private var verdictCard: some View {
        let summary = session.summary(settings: settingsStore.settings)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(tint(for: summary).opacity(0.15))
                    Image(systemName: icon(for: summary))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(tint(for: summary))
                }
                .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.title)
                        .font(Theme.headline(17))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(summary.detail)
                        .font(Theme.body(13.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                if let target = session.selectedTarget {
                    Badge(text: "Target · \(target.kind.displayName)", tint: Theme.amber, systemImage: "scope")
                } else {
                    Badge(text: "No target selected", tint: Theme.textSecondary, systemImage: "hand.tap")
                }
                if let pocketIndex = session.selectedPocketIndex,
                   let pocket = settingsStore.settings.pockets.first(where: { $0.index == pocketIndex }) {
                    Badge(text: "Pocket · \(pocket.name)", tint: Theme.cyan, systemImage: "circle.dashed")
                }
                if let chainCount = session.solution(settings: settingsStore.settings)?.secondaryCoinPaths.count,
                   chainCount > 0 {
                    Badge(text: "Chain +\(chainCount)", tint: Color(hex: 0xFF6BCE), systemImage: "point.3.connected.trianglepath.dotted")
                }
            }

            if settingsStore.settings.alignmentAssistEnabled, let lock = session.alignmentLock {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.cyan)
                    Text("Aligned · \(lock.targetKind.displayName) → \(lock.pocketName) · \(String(format: "%.1f", lock.cutAngleDegrees))° cut")
                        .font(Theme.caption(12))
                        .foregroundStyle(Theme.cyan)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.cyan.opacity(0.10)))
            }
        }
        .card(padding: 16)
        .animation(.easeInOut(duration: 0.2), value: summary.title)
        .animation(.easeInOut(duration: 0.2), value: summary.detail)
        .animation(.easeInOut(duration: 0.15), value: session.alignmentLock?.coinID)
        .animation(.easeInOut(duration: 0.15), value: session.alignmentLock?.pocketIndex)
    }

    private func tint(for summary: ShotSummary) -> Color {
        if summary.isPositive { return Theme.mint }
        if summary.isWarning { return Theme.amber }
        return Theme.lime
    }

    private func icon(for summary: ShotSummary) -> String {
        if summary.isPositive { return "checkmark.circle.fill" }
        if summary.isWarning { return "exclamationmark.triangle.fill" }
        if summary.title.hasPrefix("Aim") || summary.title.hasPrefix("No shot") { return "scope" }
        return "arrow.triangle.turn.up.right.diamond.fill"
    }

    private func issueCard(_ issue: AutoAimIssue) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.amber)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text("Auto-aim note")
                    .font(Theme.caption(11))
                    .foregroundStyle(Theme.amber)
                Text(AutoAimIssueText.describe(issue, coins: session.coins))
                    .font(Theme.body(13.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.amber.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.amber.opacity(0.2), lineWidth: 1))
    }

    // MARK: - Playable Demo Board

    private var playDemoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("PLAY DEMO BOARD")
                    .font(Theme.caption(11))
                    .tracking(1.2)
                    .foregroundStyle(Theme.lime)
                Spacer()
                HStack(spacing: 6) {
                    Badge(text: "W \(session.pottedWhiteCount)", tint: Color(hex: 0xF2E6CE))
                    Badge(text: "B \(session.pottedBlackCount)", tint: Theme.textSecondary)
                    Badge(text: "Q \(session.pottedQueenCount)", tint: Theme.danger)
                }
            }

            HStack {
                Text("Shot power")
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.textSecondary)
                Slider(value: $session.shotPower, in: 0.15...1.0)
                    .tint(Theme.lime)
                    .disabled(session.isSimulating)
                Text("\(Int((session.shotPower * 100).rounded()))%")
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.lime)
                    .frame(width: 42, alignment: .trailing)
            }

            HStack(spacing: 10) {
                PrimaryButton(
                    title: session.isSimulating ? "Shooting…" : "Shoot",
                    systemImage: "play.fill",
                    isEnabled: !session.isSimulating && session.striker != nil
                ) {
                    session.shoot(settings: settingsStore.settings)
                }
                SecondaryButton(title: "Reset", systemImage: "arrow.counterclockwise") {
                    session.resetDemoBoard(settings: settingsStore.settings)
                    Haptics.select()
                }
            }

            if let message = session.lastPlayMessage {
                Text(message)
                    .font(Theme.body(12.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: 16)
    }

    // MARK: - Aim controls

    private var aimControlsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("FINE AIM")
                    .font(Theme.caption(11))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Text(angleText)
                    .font(Theme.mono(13))
                    .foregroundStyle(Theme.lime)
            }

            Slider(value: aimDegreesBinding, in: -180...180)
                .tint(Theme.lime)
                .accessibilityLabel("Aim angle")
                .accessibilityValue(angleText)

            HStack(spacing: 8) {
                nudgeButton(label: "−5°", degrees: -5)
                nudgeButton(label: "−0.5°", degrees: -0.5)
                nudgeButton(label: "+0.5°", degrees: 0.5)
                nudgeButton(label: "+5°", degrees: 5)
            }

            HStack(spacing: 10) {
                PrimaryButton(title: "Snap to pot", systemImage: "target", isEnabled: session.selectedTargetID != nil) {
                    session.snapAim(settings: settingsStore.settings)
                    if session.lastAutoAimIssue == nil {
                        Haptics.success()
                    } else {
                        Haptics.warning()
                    }
                }
                SecondaryButton(title: "Best shots", systemImage: "list.number", tint: Theme.lime) {
                    showBestShot = true
                }
            }

            Text("Drag the glowing handle (or anywhere on the board) to rotate. Drag a coin or the striker to move it. Tap a coin to target it, tap a pocket to choose where it should drop. With alignment assist on, the aim locks when you get close to a pot.")
                .font(Theme.body(12.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 16)
    }

    private var angleText: String {
        String(format: "%.1f°", GeometryMath.degrees(fromRadians: session.aimAngle))
    }

    private var aimDegreesBinding: Binding<Double> {
        Binding(
            get: { GeometryMath.degrees(fromRadians: session.aimAngle) },
            set: { newValue in
                session.setAimAngle(GeometryMath.radians(fromDegrees: newValue))
            }
        )
    }

    private func nudgeButton(label: String, degrees: Double) -> some View {
        Button {
            session.nudgeAim(degrees: degrees)
            Haptics.tap()
        } label: {
            Text(label)
                .font(Theme.caption(12))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surfaceHigh))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(label.replacingOccurrences(of: "−", with: "minus ").replacingOccurrences(of: "+", with: "plus ") + " degrees")
    }

    // MARK: - Quick actions

    private var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Board tools")
            HStack(spacing: 10) {
                toolButton(title: "Edit pieces", systemImage: "circle.grid.3x3", tint: Theme.cyan) {
                    showPieceEditor = true
                }
                toolButton(title: "Calibrate", systemImage: "viewfinder", tint: Theme.amber) {
                    router.push(.calibration)
                }
                toolButton(title: "Settings", systemImage: "slider.horizontal.3", tint: Theme.lime) {
                    router.push(.aimingSettings)
                }
            }
        }
    }

    private func toolButton(title: String, systemImage: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(Theme.caption(12))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 78)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(PressScaleStyle())
    }

    private var warningsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.amber)
                Text("Detection notes")
                    .font(Theme.caption(12))
                    .foregroundStyle(Theme.amber)
                Spacer()
                Button("Fix in Edit pieces") {
                    showPieceEditor = true
                }
                .font(Theme.caption(12))
                .foregroundStyle(Theme.lime)
            }
            ForEach(session.detectionWarnings, id: \.self) { warning in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(Theme.amber.opacity(0.7))
                        .frame(width: 5, height: 5)
                        .padding(.top, 6)
                    Text(warning)
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card(padding: 14)
    }
}
