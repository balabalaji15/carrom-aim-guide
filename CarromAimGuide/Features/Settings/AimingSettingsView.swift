import SwiftUI
import CarromEngine

/// All aiming preferences: line appearance, guide length, prediction toggles, drag sensitivity
/// and the board's pocket model. Every change is saved immediately and previewed live.
struct AimingSettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var hexDraft: String = ""
    @State private var hexError: String?

    private var settings: AimSettings { settingsStore.settings }

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(
                        eyebrow: "Tuning",
                        title: "Aiming Settings",
                        subtitle: "Shape how the guide looks and how the physics behaves. Changes apply instantly to the Aim Assistant."
                    )

                    previewCard
                    lineAppearanceCard
                    guidanceCard
                    predictionCard
                    interactionCard
                    boardModelCard
                    resetCard
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 8)
                .padding(.bottom, 44)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Aiming Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear { hexDraft = settings.lineColorHex }
        .onChange(of: settings.lineColorHex) { _, newValue in
            if AimSettings.normalizedHex(hexDraft) != newValue {
                hexDraft = newValue
            }
            hexError = nil
        }
    }

    // MARK: - Live preview

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("LIVE PREVIEW")
                    .font(Theme.caption(11))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Badge(text: "\(Int(settings.lineWidth * 10) / 10) pt · \(Int(settings.lineOpacity * 100))%", tint: Theme.lime)
            }
            SettingsPreview(settings: settings)
                .frame(height: 170)
                .frame(maxWidth: .infinity)
        }
        .card(padding: 16)
    }

    // MARK: - Line appearance

    private var lineAppearanceCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            cardTitle("Line appearance", systemImage: "paintpalette.fill", tint: Theme.lime)

            VStack(alignment: .leading, spacing: 10) {
                Text("Aim line colour")
                    .font(Theme.body(13.5))
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 10) {
                    ForEach(AimSettings.lineColorPresets, id: \.self) { hex in
                        let selected = settings.lineColorHex == hex
                        let color = Color(hexString: hex) ?? Theme.lime
                        Button {
                            settingsStore.settings.lineColorHex = hex
                            hexDraft = hex
                            Haptics.select()
                        } label: {
                            Circle()
                                .fill(color)
                                .frame(width: 32, height: 32)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Theme.background, lineWidth: selected ? 3 : 0)
                                )
                                .overlay(
                                    Circle()
                                        .strokeBorder(color.opacity(0.9), lineWidth: selected ? 2 : 0)
                                        .padding(-4)
                                )
                                .frame(width: 40, height: 40)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Colour \(hex)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 10) {
                    Text("Custom hex")
                        .font(Theme.body(13.5))
                        .foregroundStyle(Theme.textSecondary)
                    TextField("#C6FF3D", text: $hexDraft)
                        .font(Theme.mono(14))
                        .foregroundStyle(Theme.textPrimary)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(commitHex)
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .frame(maxWidth: 160)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surfaceHigh))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(hexError == nil ? Theme.stroke : Theme.danger, lineWidth: 1)
                        )
                    Button("Set", action: commitHex)
                        .font(Theme.headline(14))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 16)
                        .frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.lime))
                        .buttonStyle(PressScaleStyle())
                    Spacer(minLength: 0)
                }
                if let hexError {
                    Text(hexError)
                        .font(Theme.caption(12))
                        .foregroundStyle(Theme.danger)
                }
            }

            SettingsSlider(
                title: "Thickness",
                valueText: String(format: "%.1f pt", settings.lineWidth),
                range: 1...10,
                step: 0.5,
                binding: $settingsStore.settings.lineWidth
            )

            SettingsSlider(
                title: "Opacity",
                valueText: "\(Int((settings.lineOpacity * 100).rounded()))%",
                range: 0.15...1,
                step: 0.05,
                binding: $settingsStore.settings.lineOpacity
            )
        }
        .card(padding: 16)
    }

    private func commitHex() {
        guard let normalized = AimSettings.normalizedHex(hexDraft) else {
            hexError = "Enter a 6-digit hex colour such as #C6FF3D."
            return
        }
        settingsStore.settings.lineColorHex = normalized
        hexDraft = normalized
        hexError = nil
        Haptics.select()
    }

    // MARK: - Guidance

    private var guidanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Guidance", systemImage: "ruler.fill", tint: Theme.cyan)

            SettingsSlider(
                title: "Guide length",
                valueText: "\(Int(settings.guideLength)) units",
                range: 150...1500,
                step: 25,
                binding: $settingsStore.settings.guideLength
            )
            Text("How far the straight aiming line extends before stopping. Shorter guides keep the board uncluttered; longer guides reveal cushion rebounds.")
                .font(Theme.body(12.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            Divider().overlay(Theme.stroke)

            SettingsToggle(title: "Show arrow", subtitle: "Adds an arrow head to aiming and path lines.", systemImage: "arrow.right", isOn: $settingsStore.settings.showArrow)
            SettingsToggle(title: "Show labels", subtitle: "Shows TARGET / QUEEN tags, cut angle and POT marker.", systemImage: "tag.fill", isOn: $settingsStore.settings.showLabels)
        }
        .card(padding: 16)
    }

    // MARK: - Prediction

    private var predictionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Prediction", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill", tint: Theme.blue)

            SettingsToggle(title: "Show trajectories", subtitle: "Draws the predicted path of the first coin the striker reaches.", systemImage: "scribble.variable", isOn: $settingsStore.settings.showTrajectories)
            SettingsToggle(title: "Collision prediction", subtitle: "Computes ghost-ball contact, deflection and cut angle. Turn off for a plain aim-only ray.", systemImage: "circle.circle", isOn: $settingsStore.settings.showCollisionPrediction)
            SettingsToggle(title: "Rebound prediction", subtitle: "Continues paths off the cushions after contact.", systemImage: "arrow.uturn.left", isOn: $settingsStore.settings.showReboundPrediction)

            if settings.showReboundPrediction {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Cushion rebounds")
                        .font(Theme.body(13.5))
                        .foregroundStyle(Theme.textSecondary)
                    ThemedSegmentedControl(
                        options: [0, 1, 2, 3],
                        title: { count in
                            switch count {
                            case 0: return "None"
                            case 1: return "1"
                            case 2: return "2"
                            default: return "3"
                            }
                        },
                        selection: Binding(
                            get: { settings.reboundCount },
                            set: { settingsStore.settings.reboundCount = $0 }
                        )
                    )
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .card(padding: 16)
        .animation(.easeInOut(duration: 0.2), value: settings.showReboundPrediction)
    }

    // MARK: - Interaction

    private var interactionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Interaction", systemImage: "hand.draw.fill", tint: Theme.amber)

            SettingsSlider(
                title: "Aim sensitivity",
                valueText: String(format: "%.2f×", settings.sensitivity),
                range: 0.25...2.5,
                step: 0.05,
                binding: $settingsStore.settings.sensitivity
            )
            Text("Scales how far dragging rotates the striker. Use a lower value for fine adjustments around a pocket; higher to sweep across the board quickly.")
                .font(Theme.body(12.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            Divider().overlay(Theme.stroke)

            SettingsToggle(
                title: "Alignment assist",
                subtitle: "Magnetically locks the aim when the guide is close to a feasible pot, then adds a lock ring and cut-angle arc.",
                systemImage: "lock.fill",
                isOn: $settingsStore.settings.alignmentAssistEnabled
            )
            if settings.alignmentAssistEnabled {
                SettingsSlider(
                    title: "Snap window",
                    valueText: String(format: "±%.1f°", settings.alignmentSnapDegrees),
                    range: 1...12,
                    step: 0.5,
                    binding: $settingsStore.settings.alignmentSnapDegrees
                )
                Text("How close the aim must be before it locks. The lock releases slightly past this window so it does not flicker.")
                    .font(Theme.body(12.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: 16)
        .animation(.easeInOut(duration: 0.2), value: settings.alignmentAssistEnabled)
    }

    // MARK: - Board model

    private var boardModelCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Board model", systemImage: "circle.dashed.inset.filled", tint: Theme.coral)

            SettingsSlider(
                title: "Pocket capture radius",
                valueText: "\(Int(settings.pocketRadius)) units",
                range: 20...80,
                step: 1,
                binding: $settingsStore.settings.pocketRadius
            )
            SettingsSlider(
                title: "Pocket centre inset",
                valueText: "\(Int(settings.pocketInset)) units",
                range: 20...110,
                step: 1,
                binding: $settingsStore.settings.pocketInset
            )
            Text("These describe where pockets sit on the 1000 × 1000 board model and how close a coin’s centre must get to drop. Defaults match the standard carrom board.")
                .font(Theme.body(12.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 16)
    }

    // MARK: - Reset

    private var resetCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SecondaryButton(title: "Reset aiming settings to defaults", systemImage: "arrow.counterclockwise", tint: Theme.amber) {
                settingsStore.resetAimingSettings()
                hexDraft = settingsStore.settings.lineColorHex
                hexError = nil
                Haptics.warning()
            }
            Text("Corner alignment for the currently loaded screenshot is kept. Use Board Calibration to change it.")
                .font(Theme.body(12))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 16)
    }

    // MARK: - Helpers

    private func cardTitle(_ title: String, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 9) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
            Text(title.uppercased())
                .font(Theme.caption(11))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

// MARK: - Reusable settings controls

struct SettingsSlider: View {
    let title: String
    let valueText: String
    let range: ClosedRange<Double>
    let step: Double
    @Binding var binding: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(Theme.headline(15))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(valueText)
                    .font(Theme.mono(13))
                    .foregroundStyle(Theme.lime)
            }
            Slider(value: $binding, in: range, step: step)
                .tint(Theme.lime)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
        }
    }
}

struct SettingsToggle: View {
    let title: String
    let subtitle: String
    let systemImage: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isOn ? Theme.lime : Theme.textTertiary)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill((isOn ? Theme.lime : Theme.textTertiary).opacity(0.13)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.headline(15))
                        .foregroundStyle(Theme.textPrimary)
                    Text(subtitle)
                        .font(Theme.body(12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Theme.lime)
    }
}

// MARK: - Animated/instant preview

/// A compact schematic board that renders the current line colour, width and opacity, so the
/// user sees the effect of each control without leaving the settings screen.
private struct SettingsPreview: View {
    let settings: AimSettings

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let rect = CGRect(x: 0, y: 0, width: w, height: h)

            // Felt.
            let felt = Path(roundedRect: rect, cornerRadius: 18)
            context.fill(felt, with: .color(Color(hex: 0x10261A)))
            context.stroke(felt, with: .color(Color(hex: 0xE3B36C, opacity: 0.35)), lineWidth: 2)

            // Pockets.
            for corner in [CGPoint(x: 16, y: 16), CGPoint(x: w - 16, y: 16), CGPoint(x: w - 16, y: h - 16), CGPoint(x: 16, y: h - 16)] {
                let minPocketRadius: Double = 5
                let maxPocketRadius: Double = 11
                let rDouble = max(minPocketRadius, min(maxPocketRadius, settings.pocketRadius / 7))
                let r = CGFloat(rDouble)
                let pocketRect = CGRect(x: corner.x - r, y: corner.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: pocketRect), with: .color(Color.black.opacity(0.85)))
                context.stroke(Path(ellipseIn: pocketRect), with: .color(Theme.cyan.opacity(0.6)), lineWidth: 1)
            }

            let striker = CGPoint(x: w * 0.48, y: h * 0.82)
            let target = CGPoint(x: w * 0.60, y: h * 0.42)
            let pocket = CGPoint(x: 16, y: 16)
            let coinRadius: CGFloat = 11
            let strikerRadius: CGFloat = 15

            // Coin → pocket line.
            let toPocket = CGVector(dx: pocket.x - target.x, dy: pocket.y - target.y)
            let minLength: CGFloat = 1
            let coinLen = max(minLength, hypot(toPocket.dx, toPocket.dy))
            let coinUnit = CGVector(dx: toPocket.dx / coinLen, dy: toPocket.dy / coinLen)
            var coinPath = Path()
            coinPath.move(to: CGPoint(x: target.x + coinUnit.dx * coinRadius, y: target.y + coinUnit.dy * coinRadius))
            coinPath.addLine(to: pocket)
            let minStrokeWidth: CGFloat = 1
            let strokeWidth = max(minStrokeWidth, CGFloat(settings.lineWidth) * 0.7)
            context.stroke(coinPath, with: .color(Theme.cyan.opacity(Double(settings.lineOpacity) * 0.9)), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, dash: settings.showTrajectories ? [6, 5] : []))

            if settings.showTrajectories {
                // Ghost ball and aim line.
                let ghost = CGPoint(x: target.x - coinUnit.dx * (coinRadius + strikerRadius + 2), y: target.y - coinUnit.dy * (coinRadius + strikerRadius + 2))
                let aimColor = Color(hexString: settings.lineColorHex) ?? Theme.lime
                let minLineWidth: CGFloat = 1
                let lineWidth = max(minLineWidth, CGFloat(settings.lineWidth))
                var aim = Path()
                aim.move(to: striker)
                aim.addLine(to: ghost)
                context.stroke(
                    aim,
                    with: .color(aimColor.opacity(settings.lineOpacity)),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                if settings.showArrow {
                    let dir = CGVector(dx: ghost.x - striker.x, dy: ghost.y - striker.y)
                    let len = max(minLength, hypot(dir.dx, dir.dy))
                    let ux = dir.dx / len, uy = dir.dy / len
                    let minArrowSize: CGFloat = 8
                    let size = max(minArrowSize, lineWidth * 4)
                    var head = Path()
                    head.move(to: CGPoint(x: ghost.x - ux * size - uy * size * 0.55, y: ghost.y - uy * size + ux * size * 0.55))
                    head.addLine(to: ghost)
                    head.addLine(to: CGPoint(x: ghost.x - ux * size + uy * size * 0.55, y: ghost.y - uy * size - ux * size * 0.55))
                    context.stroke(head, with: .color(aimColor.opacity(settings.lineOpacity)), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                }
                if settings.showCollisionPrediction {
                    let ghostRect = CGRect(x: ghost.x - strikerRadius, y: ghost.y - strikerRadius, width: strikerRadius * 2, height: strikerRadius * 2)
                    context.fill(Path(ellipseIn: ghostRect), with: .color(Color.white.opacity(0.06)))
                    context.stroke(Path(ellipseIn: ghostRect), with: .color(Color.white.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6, dash: [4, 4]))
                }
                if settings.showReboundPrediction && settings.reboundCount > 0 {
                    let dir = CGVector(dx: ghost.x - striker.x, dy: ghost.y - striker.y)
                    let len = max(minLength, hypot(dir.dx, dir.dy))
                    let ux = dir.dx / len, uy = dir.dy / len
                    let perp = CGVector(dx: -uy, dy: ux)
                    var rebound = Path()
                    rebound.move(to: ghost)
                    rebound.addLine(to: CGPoint(x: ghost.x + perp.dx * 34 + ux * 20, y: ghost.y + perp.dy * 34 + uy * 20))
                    let minReboundWidth: CGFloat = 1
                    let reboundWidth = max(minReboundWidth, lineWidth * 0.8)
                    context.stroke(rebound, with: .color(Color(hex: 0x9DB9FF).opacity(settings.lineOpacity * 0.8)), style: StrokeStyle(lineWidth: reboundWidth, lineCap: .round, dash: [6, 5]))
                }
            }

            // Target coin.
            let coinRect = CGRect(x: target.x - coinRadius, y: target.y - coinRadius, width: coinRadius * 2, height: coinRadius * 2)
            context.fill(Path(ellipseIn: coinRect), with: .color(Color(hex: 0xF2E6CE)))
            context.stroke(Path(ellipseIn: coinRect), with: .color(Theme.amber), lineWidth: 2)

            // Striker.
            let strikerRect = CGRect(x: striker.x - strikerRadius, y: striker.y - strikerRadius, width: strikerRadius * 2, height: strikerRadius * 2)
            context.fill(Path(ellipseIn: strikerRect), with: .color(Color(hex: 0xFBF7EE)))
            context.stroke(Path(ellipseIn: strikerRect), with: .color(Color(hex: 0x7FA7D8)), lineWidth: 2.5)

            if settings.showLabels {
                let label = Text("PREVIEW").font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(Color.white.opacity(0.45))
                context.draw(label, at: CGPoint(x: w - 44, y: h - 14))
            }
        }
    }
}
