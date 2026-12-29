import SwiftUI
import CarromEngine

struct HomeView: View {
    @EnvironmentObject private var session: AimSession
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    brandHeader
                    heroCard
                    if session.hasBoard {
                        boardStatusCard
                            .transition(.asymmetric(insertion: .scale(scale: 0.96).combined(with: .opacity), removal: .opacity))
                    }
                    workbenchSection
                    tuningSection
                    footnote
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 10)
                .padding(.bottom, 44)
            }
            .scrollIndicators(.hidden)
        }
        .toolbar(.hidden, for: .navigationBar)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: session.hasBoard)
    }

    // MARK: - Header

    private var brandHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.lime, Theme.limeDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 46, height: 46)
                    .shadow(color: Theme.lime.opacity(0.35), radius: 14, x: 0, y: 6)
                Image(systemName: "scope")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(Theme.ink)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Carrom Aim Guide")
                    .font(Theme.title(22))
                    .foregroundStyle(Theme.textPrimary)
                Text("Think. Aim. Pot.")
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 8)
            Button {
                router.push(.appSettings)
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Theme.surface))
                    .overlay(Circle().strokeBorder(Theme.stroke, lineWidth: 1))
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("App settings")
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 9) {
                Badge(text: "Screenshot → pot plan", tint: Theme.lime)
                Text("See the pot\nbefore you shoot.")
                    .font(Theme.display(30))
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(-2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Import a Carrom Pool screenshot, auto-detect every piece, then shape the shot with ghost-ball, collision and rebound prediction.")
                    .font(Theme.body(14))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HeroAimDiagram()
                .frame(height: 138)
                .frame(maxWidth: .infinity)

            VStack(spacing: 10) {
                PrimaryButton(
                    title: session.hasBoard ? "Open current board" : "Import a screenshot",
                    systemImage: session.hasBoard ? "scope" : "photo.on.rectangle.angled"
                ) {
                    router.push(session.hasBoard ? .assistant : .importScreenshot)
                }
                HStack(spacing: 10) {
                    SecondaryButton(title: "Try demo board", systemImage: "sparkles") {
                        session.loadDemoBoard(settings: settingsStore.settings)
                        Haptics.success()
                        router.push(.assistant)
                    }
                    SecondaryButton(title: "Import", systemImage: "square.and.arrow.down") {
                        router.push(.importScreenshot)
                    }
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.surfaceHigh, Theme.surface],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Theme.lime.opacity(0.20), lineWidth: 1)
        )
    }

    // MARK: - Current board

    private var boardStatusCard: some View {
        Button {
            router.push(.assistant)
        } label: {
            HStack(spacing: 14) {
                Group {
                    if let image = session.presentedImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Theme.surfaceHigh
                    }
                }
                .frame(width: 74, height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))

                VStack(alignment: .leading, spacing: 5) {
                    Text("BOARD READY")
                        .font(Theme.caption(10))
                        .tracking(1.1)
                        .foregroundStyle(Theme.lime)
                    Text(session.sourceLabel)
                        .font(Theme.headline(16))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(session.pieceDetectionSummary)
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.lime))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(PressScaleStyle())
    }

    // MARK: - Workbench

    private var workbenchSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Workbench")
            NavRow(
                systemImage: "scope",
                title: "Aim Assistant",
                subtitle: session.hasBoard
                    ? "Board loaded · \(session.pieceDetectionSummary)"
                    : "Tune aim, drag pieces and preview collision paths",
                tint: Theme.lime
            ) {
                router.push(.assistant)
            }
            NavRow(
                systemImage: "photo.on.rectangle.angled",
                title: "Screenshot Import",
                subtitle: "Pick from Photos, paste, or load the demo board",
                tint: Theme.cyan
            ) {
                router.push(.importScreenshot)
            }
            NavRow(
                systemImage: "viewfinder",
                title: "Board Calibration",
                subtitle: "Align the four corners to the playing surface",
                tint: Theme.amber
            ) {
                router.push(.calibration)
            }
            NavRow(
                systemImage: "pip.enter",
                title: "Live Assistance",
                subtitle: "Floating PiP guide on iOS 27+ · Camera Assist on any iOS 17+",
                tint: Theme.blue
            ) {
                router.push(.liveAssist)
            }
        }
    }

    // MARK: - Tuning

    private var tuningSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Tuning")
            NavRow(
                systemImage: "slider.horizontal.3",
                title: "Aiming Settings",
                subtitle: "Line color, thickness, guide length, collisions, rebounds, sensitivity",
                tint: Theme.lime
            ) {
                router.push(.aimingSettings)
            }
            NavRow(
                systemImage: "gearshape",
                title: "App Settings",
                subtitle: "About, honest limitations, and reset options",
                tint: Theme.textSecondary
            ) {
                router.push(.appSettings)
            }
        }
    }

    private var footnote: some View {
        Text("Independent training aid for carrom fans. Not affiliated with or endorsed by Miniclip or Carrom Pool. The guide never overlays other apps and never injects touches.")
            .font(Theme.body(11.5))
            .foregroundStyle(Theme.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }
}

// MARK: - Hero diagram

/// A decorative, animated schematic of the ghost-ball method: striker → ghost ball → coin → pocket.
private struct HeroAimDiagram: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.6) / 2.6
            Canvas { context, size in
                draw(in: &context, size: size, phase: phase)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(hex: 0x0C110D))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, phase: Double) {
        let w = size.width
        let h = size.height
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * w, y: y * h) }

        // Felt table.
        context.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(Color(hex: 0x0E1510)))

        // Pockets.
        let pocketPositions = [p(0.07, 0.14), p(0.93, 0.14), p(0.93, 0.86), p(0.07, 0.86)]
        for position in pocketPositions {
            let rect = CGRect(x: position.x - 7, y: position.y - 7, width: 14, height: 14)
            context.fill(Path(ellipseIn: rect), with: .color(Color.black.opacity(0.85)))
            context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.14)), lineWidth: 1)
        }

        // Faint centre circle.
        let center = p(0.5, 0.5)
        context.stroke(
            Path(ellipseIn: CGRect(x: center.x - 34, y: center.y - 34, width: 68, height: 68)),
            with: .color(Color(hex: 0xE3B36C, opacity: 0.13)),
            lineWidth: 1.2
        )

        let pocket = p(0.07, 0.14)
        let coin = p(0.52, 0.42)
        let striker = p(0.76, 0.82)
        let coinRadius: CGFloat = 13
        let strikerRadius: CGFloat = 17
        let gap = coinRadius + strikerRadius

        // Coin → pocket direction.
        let toPocket = CGVector(dx: pocket.x - coin.x, dy: pocket.y - coin.y)
        let minLength: CGFloat = 1
        let pocketLength = max(minLength, hypot(toPocket.dx, toPocket.dy))
        let unit = CGVector(dx: toPocket.dx / pocketLength, dy: toPocket.dy / pocketLength)
        let ghost = CGPoint(x: coin.x - unit.dx * gap, y: coin.y - unit.dy * gap)

        // Coin path to pocket.
        var coinPath = Path()
        coinPath.move(to: CGPoint(x: coin.x + unit.dx * coinRadius, y: coin.y + unit.dy * coinRadius))
        coinPath.addLine(to: pocket)
        context.stroke(
            coinPath,
            with: .color(Color(hex: 0x5CE1E6).opacity(0.9)),
            style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [7, 6], dashPhase: -CGFloat(phase * 26))
        )
        // Arrow head at pocket end.
        let tip = CGPoint(x: coin.x + unit.dx * (pocketLength * 0.55), y: coin.y + unit.dy * (pocketLength * 0.55))
        let perp = CGVector(dx: -unit.dy, dy: unit.dx)
        var arrow = Path()
        arrow.move(to: CGPoint(x: tip.x - unit.dx * 14 + perp.dx * 7, y: tip.y - unit.dy * 14 + perp.dy * 7))
        arrow.addLine(to: tip)
        arrow.addLine(to: CGPoint(x: tip.x - unit.dx * 14 - perp.dx * 7, y: tip.y - unit.dy * 14 - perp.dy * 7))
        context.stroke(arrow, with: .color(Color(hex: 0x5CE1E6)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))

        // Striker → ghost aim line.
        let toGhost = CGVector(dx: ghost.x - striker.x, dy: ghost.y - striker.y)
        let minLength: CGFloat = 1
        let ghostLength = max(minLength, hypot(toGhost.dx, toGhost.dy))
        let aimUnit = CGVector(dx: toGhost.dx / ghostLength, dy: toGhost.dy / ghostLength)
        var aim = Path()
        aim.move(to: CGPoint(x: striker.x + aimUnit.dx * strikerRadius, y: striker.y + aimUnit.dy * strikerRadius))
        aim.addLine(to: ghost)
        context.stroke(
            aim,
            with: .color(Theme.lime),
            style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [10, 7], dashPhase: -CGFloat(phase * 34))
        )

        // Pulses travelling along the aim line.
        let pulseRect = CGRect(x: striker.x + aimUnit.dx * 40 - 3, y: striker.y + aimUnit.dy * 40 - 3, width: 6, height: 6)
        context.fill(Path(ellipseIn: pulseRect), with: .color(Theme.lime.opacity(0.9)))

        // Ghost ball ring.
        let ghostRect = CGRect(x: ghost.x - strikerRadius, y: ghost.y - strikerRadius, width: strikerRadius * 2, height: strikerRadius * 2)
        context.fill(Path(ellipseIn: ghostRect), with: .color(Color.white.opacity(0.07)))
        context.stroke(
            Path(ellipseIn: ghostRect),
            with: .color(Color.white.opacity(0.85)),
            style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 4])
        )

        // Target coin.
        let coinRect = CGRect(x: coin.x - coinRadius, y: coin.y - coinRadius, width: coinRadius * 2, height: coinRadius * 2)
        context.fill(Path(ellipseIn: coinRect), with: .color(Color(hex: 0xF2E6CE)))
        context.stroke(Path(ellipseIn: coinRect), with: .color(Color(hex: 0xFFC857)), lineWidth: 2.5)
        let innerRect = coinRect.insetBy(dx: 5, dy: 5)
        context.stroke(Path(ellipseIn: innerRect), with: .color(Color(hex: 0xB59A72, opacity: 0.7)), lineWidth: 1.2)

        // Striker.
        let strikerRect = CGRect(x: striker.x - strikerRadius, y: striker.y - strikerRadius, width: strikerRadius * 2, height: strikerRadius * 2)
        context.fill(Path(ellipseIn: strikerRect), with: .color(Color(hex: 0xFBF7EE)))
        context.stroke(Path(ellipseIn: strikerRect), with: .color(Color(hex: 0x7FA7D8)), lineWidth: 3)
        let strikerDot = strikerRect.insetBy(dx: 7, dy: 7)
        context.stroke(Path(ellipseIn: strikerDot), with: .color(Color(hex: 0x7FA7D8, opacity: 0.6)), lineWidth: 1.4)

        // Tiny labels.
        let ghostLabel = Text("GHOST BALL").font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(Color.white.opacity(0.7))
        context.draw(ghostLabel, at: CGPoint(x: ghost.x + 6, y: ghost.y + strikerRadius + 11))
        let strikeLabel = Text("STRIKER").font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(Color.white.opacity(0.55))
        context.draw(strikeLabel, at: CGPoint(x: striker.x - 6, y: striker.y + strikerRadius + 11))
    }
}
