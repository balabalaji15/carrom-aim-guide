import SwiftUI
import CarromEngine

// MARK: - Best shot sheet

/// Ranked pot suggestions from `AutoCoach`. Tapping a row applies its target, pocket and aim angle.
struct BestShotSheet: View {
    @EnvironmentObject private var session: AimSession
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground().ignoresSafeArea()
                let recommendations = session.recommendations(settings: settingsStore.settings, limit: 6)

                if recommendations.isEmpty {
                    ScrollView {
                        EmptyStateCard(
                            systemImage: "list.number",
                            title: "No direct pot available",
                            message: "No coin has a clear line to a pocket from the striker's current position. Try dragging the striker or a blocking coin, or aim manually."
                        )
                        .padding(Theme.pagePadding)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Ranked by cut angle, coin-to-pocket distance and striker distance. Tap one to load it onto the board.")
                                .font(Theme.body(13))
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 4)

                            ForEach(Array(recommendations.enumerated()), id: \.offset) { index, recommendation in
                                recommendationRow(index: index, recommendation: recommendation)
                            }
                        }
                        .padding(.horizontal, Theme.pagePadding)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .navigationTitle("Best shots")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(Theme.lime)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func recommendationRow(index: Int, recommendation: ShotRecommendation) -> some View {
        let isCurrent = session.selectedTargetID == recommendation.coinID && session.selectedPocketIndex == recommendation.pocketIndex
        return Button {
            session.applyRecommendation(recommendation)
            dismiss()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(isCurrent ? Theme.lime : Theme.surfaceHigh)
                    Text("\(index + 1)")
                        .font(Theme.headline(15))
                        .foregroundStyle(isCurrent ? Theme.ink : Theme.textPrimary)
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        kindDot(recommendation.targetKind)
                        Text("\(recommendation.targetKind.displayName) → \(recommendation.pocketName)")
                            .font(Theme.headline(15))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    HStack(spacing: 8) {
                        Label(String(format: "%.1f° cut", recommendation.cutAngleDegrees), systemImage: "angle")
                        Label("\(recommendation.pocketShortName) pocket", systemImage: "circle.dashed")
                    }
                    .font(Theme.caption(11))
                    .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(Int((recommendation.score * 100).rounded()))")
                        .font(Theme.title(18))
                        .foregroundStyle(Theme.lime)
                    Text("score")
                        .font(Theme.caption(9))
                        .tracking(0.8)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(isCurrent ? Theme.lime.opacity(0.10) : Theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(isCurrent ? Theme.lime.opacity(0.5) : Theme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(PressScaleStyle())
    }

    private func kindDot(_ kind: PieceKind) -> some View {
        Circle()
            .fill(dotColor(kind))
            .frame(width: 10, height: 10)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.8))
    }

    private func dotColor(_ kind: PieceKind) -> Color {
        switch kind {
        case .white: return Color(hex: 0xF2E6CE)
        case .black: return Color(hex: 0x3A3D42)
        case .queen: return Color(hex: 0xC8392E)
        case .striker: return Color(hex: 0xFBF7EE)
        }
    }
}

// MARK: - Piece editor sheet

/// Manual correction surface for detected pieces: relabel, delete, add, reset the striker, or
/// fall back to the standard flower arrangement.
struct PieceEditorSheet: View {
    @EnvironmentObject private var session: AimSession
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var showResetConfirmation = false

    private var coinLimitReached: Bool { session.coins.count >= 19 }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground().ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        summaryCard
                        addCard
                        strikerCard
                        coinsCard
                        arrangementCard
                    }
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 36)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Edit pieces")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        if session.selectedTargetID != nil {
                            session.snapAim(settings: settingsStore.settings)
                        }
                        dismiss()
                    }
                    .font(Theme.headline(15))
                    .foregroundStyle(Theme.lime)
                }
            }
            .confirmationDialog(
                "Replace the current pieces with the standard flower arrangement?",
                isPresented: $showResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Use standard arrangement", role: .destructive) {
                    session.loadStandardArrangement()
                    Haptics.success()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes your detected pieces and places 9 white, 9 black, the queen and the striker.")
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Cards

    private var summaryCard: some View {
        HStack(spacing: 12) {
            StatTile(value: "\(session.coins.count)", label: "Coins", tint: Theme.lime, systemImage: "circle.grid.3x3.fill")
            StatTile(value: session.striker == nil ? "0" : "1", label: "Striker", tint: Theme.cyan, systemImage: "circle.circle.fill")
        }
    }

    private var addCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ADD A COIN")
                .font(Theme.caption(11))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)
            HStack(spacing: 10) {
                addButton(title: "White", kind: .white, tint: Color(hex: 0xF2E6CE))
                addButton(title: "Black", kind: .black, tint: Theme.textSecondary)
                addButton(title: "Queen", kind: .queen, tint: Theme.coral)
            }
            if coinLimitReached {
                Text("19 coins already on the board — remove one before adding another.")
                    .font(Theme.body(12.5))
                    .foregroundStyle(Theme.amber)
            } else {
                Text("A new coin appears near the centre, then drag it into place on the board.")
                    .font(Theme.body(12.5))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .card(padding: 16)
    }

    private func addButton(title: String, kind: PieceKind, tint: Color) -> some View {
        Button {
            let added = session.addCoin(kind: kind, settings: settingsStore.settings)
            session.selectedTargetID = added.id
            session.snapAim(settings: settingsStore.settings)
            Haptics.tap()
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(tint)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8))
                Text(title)
                    .font(Theme.headline(14))
                    .foregroundStyle(Theme.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceHigh))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
            .opacity(coinLimitReached ? 0.4 : 1)
        }
        .buttonStyle(PressScaleStyle())
        .disabled(coinLimitReached)
    }

    private var strikerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("STRIKER")
                .font(Theme.caption(11))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)
            if let striker = session.striker {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Position")
                            .font(Theme.body(13))
                            .foregroundStyle(Theme.textSecondary)
                        Text(String(format: "x %.0f · y %.0f", striker.position.x, striker.position.y))
                            .font(Theme.mono(13))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    Spacer()
                    SecondaryButton(title: "Reset to baseline", systemImage: "arrow.uturn.backward", tint: Theme.cyan) {
                        session.resetStrikerPosition()
                        Haptics.tap()
                    }
                    .frame(width: 190)
                }
            } else {
                PrimaryButton(title: "Add striker", systemImage: "plus") {
                    session.ensureStriker()
                    Haptics.tap()
                }
            }
        }
        .card(padding: 16)
    }

    private var coinsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("COINS")
                    .font(Theme.caption(11))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Text("Tap the label to change white / black / queen")
                    .font(Theme.caption(10))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 4)

            if session.coins.isEmpty {
                Text("No coins on the board. Add them above or tap “Use standard arrangement” below.")
                    .font(Theme.body(13.5))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(session.coins.enumerated()), id: \.element.id) { index, coin in
                        // `coin.id` is a fresh UUID per piece, so it is unique here.
                        coinRow(index: index, coin: coin)
                    }
                }
            }
        }
    }

    private func coinRow(index: Int, coin: CarromPiece) -> some View {
        let isTarget = session.selectedTargetID == coin.id
        return HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(Theme.caption(11))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 22, alignment: .leading)

            Menu {
                ForEach([PieceKind.white, .black, .queen], id: \.self) { kind in
                    Button {
                        session.changeKind(coin.id, to: kind)
                        if session.selectedTargetID != nil {
                            session.snapAim(settings: settingsStore.settings)
                        }
                        Haptics.select()
                    } label: {
                        Label(kind.displayName, systemImage: coin.kind == kind ? "checkmark" : "circle")
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(kindColor(coin.kind))
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.8))
                    Text(coin.kind.displayName)
                        .font(Theme.headline(14))
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.surfaceHigh))
            }

            Text(String(format: "%.0f, %.0f", coin.position.x, coin.position.y))
                .font(Theme.mono(11.5))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                session.selectTarget(isTarget ? nil : coin.id, settings: settingsStore.settings)
                Haptics.select()
            } label: {
                Image(systemName: isTarget ? "scope" : "circle.dashed")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isTarget ? Theme.amber : Theme.textTertiary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(isTarget ? Theme.amber.opacity(0.14) : Color.clear))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isTarget ? "Clear target" : "Set as target")

            Button(role: .destructive) {
                session.removePiece(coin.id)
                Haptics.tap()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.danger)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.danger.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete coin")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isTarget ? Theme.amber.opacity(0.45) : Theme.stroke, lineWidth: 1)
        )
    }

    private var arrangementCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("QUICK REBUILD")
                .font(Theme.caption(11))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)
            SecondaryButton(title: "Use standard flower arrangement", systemImage: "circle.hexagongrid.fill", tint: Theme.lime) {
                showResetConfirmation = true
            }
            Text("Places the queen in the centre, six coins in the inner ring and twelve in the outer ring, plus the striker on the lower baseline.")
                .font(Theme.body(12.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 16)
    }

    private func kindColor(_ kind: PieceKind) -> Color {
        switch kind {
        case .white: return Color(hex: 0xF2E6CE)
        case .black: return Color(hex: 0x3A3D42)
        case .queen: return Color(hex: 0xC8392E)
        case .striker: return Color(hex: 0xFBF7EE)
        }
    }
}
