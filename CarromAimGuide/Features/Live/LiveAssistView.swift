import SwiftUI
import CarromEngine

/// Live Assistance screen: explains the two supported live routes (iOS 27 Screen Assist with a
/// floating PiP auto-coach, and Camera Assist on any supported iOS), starts/stops the session and
/// shows the live monitor, best-pot recommendation and honest caveats.
struct LiveAssistView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var router: AppRouter
    @StateObject private var model = LiveAssistModel()

    private var isScreenSupported: Bool {
        if #available(iOS 27.0, *) { return true }
        return false
    }

    private var isSessionActive: Bool {
        model.status == .starting || model.status == .running
    }

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(
                        eyebrow: "Live",
                        title: "Live Assistance",
                        subtitle: "A genuinely supported way to get aim guidance while you play — no fake overlay, no touch injection."
                    )
                    modeCard
                    controlCard
                    monitorCard
                    recommendationCard
                    howItWorksCard
                    honestyCard
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 8)
                .padding(.bottom, 44)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Live Assistance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear {
            model.updateSettings(settingsStore.settings)
            if !isScreenSupported && model.mode == .screen {
                model.mode = .camera
            }
        }
        .onChange(of: settingsStore.settings) { _, newValue in
            model.updateSettings(newValue)
        }
        .onDisappear {
            model.stop()
        }
    }

    // MARK: - Mode

    private var modeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.lime)
                Text("CHOOSE A LIVE MODE")
                    .font(Theme.caption(11))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                if isScreenSupported {
                    Badge(text: "iOS 27 ready", tint: Theme.mint, systemImage: "checkmark.seal.fill")
                } else {
                    Badge(text: "Screen needs iOS 27", tint: Theme.amber)
                }
            }

            ThemedSegmentedControl(
                options: LiveAssistMode.allCases,
                title: { mode in
                    if mode == .screen && !isScreenSupported { return "Screen (iOS 27+)" }
                    return mode.title
                },
                selection: Binding(
                    get: { model.mode },
                    set: { newMode in
                        guard newMode != model.mode else { return }
                        if isSessionActive { model.stop() }
                        model.mode = newMode
                        Haptics.select()
                    }
                )
            )
            .opacity(isSessionActive ? 0.45 : 1)
            .allowsHitTesting(!isSessionActive)

            Text(modeDescription)
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.mode == .screen {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.cyan)
                        .padding(.top, 1)
                    Text("iOS only shares your screen after you confirm it in the system picker. Capture stops the moment you tap Stop, and nothing is recorded or uploaded.")
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.cyan.opacity(0.08)))
            }
        }
        .card(padding: 16)
    }

    private var modeDescription: String {
        switch model.mode {
        case .screen:
            if isScreenSupported {
                return "Screen Assist uses the iOS 27 system content picker to capture the display you choose, analyses it on-device, and floats an annotated guide in a Picture-in-Picture window so you can keep Carrom Pool in the foreground."
            } else {
                return "Screen Assist requires iOS 27 or later. Your device can still use Camera Assist below."
            }
        case .camera:
            return "Camera Assist uses the rear camera on any supported iPhone. Film a physical carrom board for real practice, or film another screen running the game. The annotated guide appears in the monitor below."
        }
    }

    // MARK: - Controls & status

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(statusTint.opacity(0.16))
                        .frame(width: 40, height: 40)
                    if isSessionActive {
                        ProgressView()
                            .controlSize(.small)
                            .tint(statusTint)
                    } else {
                        Image(systemName: statusIcon)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(statusTint)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(statusTitle)
                        .font(Theme.headline(16))
                        .foregroundStyle(Theme.textPrimary)
                    Text(model.statusMessage)
                        .font(Theme.body(13.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if let error = model.errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.amber)
                        .padding(.top, 1)
                    Text(error)
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.amber.opacity(0.10)))
            }

            if model.cameraDenied {
                SecondaryButton(title: "Open iPhone Settings", systemImage: "gearshape.fill", tint: Theme.amber) {
                    openSettings()
                }
            }

            if isSessionActive {
                HStack(spacing: 10) {
                    SecondaryButton(
                        title: model.isBoardLocked ? "Unlock board" : "Lock board",
                        systemImage: model.isBoardLocked ? "lock.open.fill" : "lock.fill",
                        tint: model.isBoardLocked ? Theme.cyan : Theme.lime,
                        isEnabled: model.boardDetected || model.isBoardLocked
                    ) {
                        model.toggleBoardLock()
                        Haptics.select()
                    }
                    SecondaryButton(title: "Stop", systemImage: "stop.fill", tint: Theme.danger) {
                        model.stop()
                        Haptics.tap()
                    }
                }
            } else {
                PrimaryButton(title: "Start \(model.mode.title)", systemImage: startIcon) {
                    model.updateSettings(settingsStore.settings)
                    model.start(mode: model.mode)
                    Haptics.tap()
                }
            }

            if model.mode == .screen {
                HStack(spacing: 8) {
                    pipChip
                    if model.status == .running && model.analysisCount > 0 {
                        Badge(text: "\(model.analysisCount) analyses", tint: Theme.textTertiary, systemImage: "waveform.path.ecg")
                    }
                    Spacer(minLength: 0)
                }
                if let pipError = model.pipError {
                    Text(pipError)
                        .font(Theme.body(12.5))
                        .foregroundStyle(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card(padding: 16)
    }

    private var pipChip: some View {
        let text: String
        let tint: Color
        let icon: String
        if model.pipActive {
            text = "Floating PiP active"
            tint = Theme.mint
            icon = "pip.enter"
        } else if model.status == .running {
            text = "PiP starting…"
            tint = Theme.amber
            icon = "pip.enter"
        } else if model.status == .starting {
            text = "PiP arms when capture starts"
            tint = Theme.textSecondary
            icon = "pip.enter"
        } else {
            text = "PiP off"
            tint = Theme.textTertiary
            icon = "pip.exit"
        }
        return Badge(text: text, tint: tint, systemImage: icon)
    }

    private var statusTitle: String {
        switch model.status {
        case .idle: return "Not running"
        case .starting: return model.mode == .screen ? "Waiting for screen picker" : "Starting camera"
        case .running: return model.mode == .screen ? "Screen Assist live" : "Camera Assist live"
        case .failed: return "Couldn't start"
        }
    }

    private var statusTint: Color {
        switch model.status {
        case .idle: return Theme.textTertiary
        case .starting: return Theme.amber
        case .running: return Theme.mint
        case .failed: return Theme.danger
        }
    }

    private var statusIcon: String {
        switch model.status {
        case .idle: return "pause.fill"
        case .starting: return "hourglass"
        case .running: return "dot.radiowaves.left.and.right"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var startIcon: String {
        model.mode == .screen ? "rectangle.inset.filled.and.person.filled" : "camera.fill"
    }

    // MARK: - Monitor

    private var monitorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("LIVE MONITOR")
                    .font(Theme.caption(11))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                if model.mode == .screen {
                    Badge(
                        text: model.pipActive ? "Also floating in PiP" : "PiP anchor view",
                        tint: model.pipActive ? Theme.mint : Theme.textTertiary,
                        systemImage: "pip.enter"
                    )
                } else {
                    Badge(
                        text: model.status == .running ? "Camera live" : "Camera idle",
                        tint: model.status == .running ? Theme.mint : Theme.textTertiary,
                        systemImage: "camera.fill"
                    )
                }
            }

            let ratio = CGFloat(min(max(model.previewAspect, 0.4), 2.2))
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.black)
                PiPMonitorRepresentable(container: model.pipManager.sourceContainer)
                if model.analysisCount == 0 {
                    monitorPlaceholder
                }
            }
            .aspectRatio(ratio, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(model.pipActive ? Theme.mint.opacity(0.6) : Theme.strokeStrong, lineWidth: model.pipActive ? 2 : 1)
            )
            .animation(.easeInOut(duration: 0.25), value: model.previewAspect)
            .animation(.easeInOut(duration: 0.25), value: model.pipActive)

            HStack(spacing: 8) {
                InfoMiniTile(title: "BOARD", value: model.boardDetected ? "Locked" : (model.analysisCount > 0 ? "Searching" : "—"))
                InfoMiniTile(title: "PIECES", value: model.analysisCount > 0 ? "\(model.pieceCount)" : "—")
                InfoMiniTile(title: "UPDATE", value: model.analysisCount > 0 ? "≈2×/s" : "—")
            }
        }
        .card(padding: 16)
    }

    private var monitorPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: model.mode == .screen ? "pip.enter" : "camera.viewfinder")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            Text(monitorPlaceholderText)
                .font(Theme.body(13.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }

    private var monitorPlaceholderText: String {
        switch model.status {
        case .idle:
            return model.mode == .screen
                ? "The annotated guide appears here as soon as screen sharing starts."
                : "The annotated camera view appears here once Camera Assist starts."
        case .starting:
            return "Waiting for live frames…"
        case .running:
            return "Looking for the board and pieces…"
        case .failed:
            return "No live preview."
        }
    }

    // MARK: - Recommendation

    private var recommendationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("AUTO-COACH")
                    .font(Theme.caption(11))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                if model.status == .running && model.analysisCount > 0 {
                    Badge(text: "Live", tint: Theme.mint, systemImage: "dot.radiowaves.left.and.right")
                }
            }

            if let primary = model.recommendations.first {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(primary.targetKind.displayName) → \(primary.pocketName)")
                        .font(Theme.title(22))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Badge(text: String(format: "%.1f° cut", primary.cutAngleDegrees), tint: Theme.lime, systemImage: "angle")
                        Badge(text: "Score \(Int((primary.score * 100).rounded()))", tint: Theme.cyan)
                        Badge(text: "\(primary.pocketShortName) pocket", tint: Theme.amber, systemImage: "circle.dashed")
                    }
                }

                let others = Array(model.recommendations.dropFirst())
                if !others.isEmpty {
                    Divider().overlay(Theme.stroke)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("OTHER OPTIONS")
                            .font(Theme.caption(10))
                            .tracking(1.1)
                            .foregroundStyle(Theme.textTertiary)
                        ForEach(Array(others.enumerated()), id: \.offset) { index, option in
                            HStack(spacing: 10) {
                                Text("\(index + 2)")
                                    .font(Theme.caption(11))
                                    .foregroundStyle(Theme.textTertiary)
                                    .frame(width: 16, alignment: .leading)
                                Text("\(option.targetKind.displayName) → \(option.pocketName)")
                                    .font(Theme.headline(14))
                                    .foregroundStyle(Theme.textSecondary)
                                Spacer(minLength: 6)
                                Text(String(format: "%.1f° cut", option.cutAngleDegrees))
                                    .font(Theme.mono(12))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }

                Text("To act on this in the game: aim the striker along the lime line toward the dashed ghost ball. The guide does not control the game.")
                    .font(Theme.body(12.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: emptyRecommendationIcon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(emptyRecommendationTint)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(emptyRecommendationTitle)
                            .font(Theme.headline(16))
                            .foregroundStyle(Theme.textPrimary)
                        Text(model.analysisCount > 0 ? model.summaryText : emptyRecommendationMessage)
                            .font(Theme.body(13.5))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .card(padding: 16)
        .animation(.easeInOut(duration: 0.2), value: model.recommendations.first?.coinID)
        .animation(.easeInOut(duration: 0.2), value: model.recommendations.first?.pocketIndex)
    }

    private var emptyRecommendationTitle: String {
        switch model.status {
        case .idle: return "No live session"
        case .starting: return "Waiting for frames"
        case .running: return model.analysisCount == 0 ? "Waiting for frames" : "No direct pot right now"
        case .failed: return "Session couldn't start"
        }
    }

    private var emptyRecommendationMessage: String {
        "When the whole playing surface is visible with the striker and coins, the best pot, cut angle and aim line appear here and in the floating PiP guide."
    }

    private var emptyRecommendationIcon: String {
        model.status == .running ? "scope" : "sparkle.magnifyingglass"
    }

    private var emptyRecommendationTint: Color {
        model.status == .running ? Theme.lime : Theme.textTertiary
    }

    // MARK: - How it works

    private var howItWorksCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("HOW IT WORKS")
                .font(Theme.caption(11))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)
            if model.mode == .screen {
                step(1, "Tap Start Screen Assist. The iOS 27 system picker asks what to share — choose the Carrom Pool window (best) or the full screen.")
                step(2, "Once capture begins, this app asks iOS to float the annotated guide in a Picture-in-Picture window.")
                step(3, "Switch to Carrom Pool. The PiP window stays above the game and refreshes about twice a second with the best pot, aim line, ghost ball and cut angle.")
                step(4, "Line the in-game aim line up with the guide yourself. Return here and tap Stop when finished.")
            } else {
                step(1, "Tap Start Camera Assist and allow camera access.")
                step(2, "Point the rear camera at a physical carrom board, or at another screen showing the game. Keep the whole playing surface in frame.")
                step(3, "The monitor above analyses frames about twice a second and draws the ghost-ball aim line and best pot over the live picture.")
                step(4, "Hold the phone steady for the cleanest tracking. Tap Stop when finished.")
            }
        }
        .card(padding: 16)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(Theme.caption(12))
                .foregroundStyle(Theme.ink)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Theme.lime))
            Text(text)
                .font(Theme.body(13.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
    }

    // MARK: - Honesty

    private var honestyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.amber)
                Text("WHAT TO EXPECT")
                    .font(Theme.caption(11))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textTertiary)
            }
            caveat("The floating PiP window is view-only. iOS gives apps no way to receive touches inside PiP, and the guide never injects touches into another app.")
            caveat("Screen Assist cannot draw a transparent overlay over Carrom Pool — iOS does not allow that. The legal route is capture + a floating PiP video. If you share the entire screen, the PiP window can appear inside the captured picture (a small mirror); sharing just the game window avoids that.")
            caveat("The app only sees pixels. It cannot read the game’s internal aim line, striker strength or turn state, so every prediction is an estimate from vision + physics.")
            caveat("Diagnostics: the capture, analysis and PiP code paths were written against Apple’s iOS 27 documentation but could not be run on a physical device in this environment. Treat Live Assistance as the most experimental part of the app.")
            caveat("Independent project — not affiliated with or endorsed by Miniclip. Follow the game publisher’s fair-play rules.")
        }
        .card(padding: 16)
    }

    private func caveat(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Circle()
                .fill(Theme.amber.opacity(0.75))
                .frame(width: 5, height: 5)
                .padding(.top, 6)
            Text(text)
                .font(Theme.body(13))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Helpers

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

/// Embeds the PiP anchor / live monitor view. The same view instance is the PiP source anchor, so
/// keeping it in the hierarchy is what lets iOS animate and manage the floating window.
struct PiPMonitorRepresentable: UIViewRepresentable {
    let container: PiPSourceContainerView

    func makeUIView(context: Context) -> PiPSourceContainerView {
        container
    }

    func updateUIView(_ uiView: PiPSourceContainerView, context: Context) {}
}
