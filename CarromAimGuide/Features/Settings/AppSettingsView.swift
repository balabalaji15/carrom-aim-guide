import SwiftUI
import CarromEngine

/// About, honest capability notes, and reset actions.
struct AppSettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var session: AimSession
    @EnvironmentObject private var router: AppRouter

    @State private var showResetAll = false
    @State private var showClearBoard = false

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(
                        eyebrow: "Preferences",
                        title: "App Settings",
                        subtitle: "How the guide works, what it deliberately does not do, and ways to reset your data."
                    )

                    aboutCard
                    capabilitiesCard
                    limitationsCard
                    preferencesCard
                    dataCard
                    creditsCard
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 8)
                .padding(.bottom, 44)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("App Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .confirmationDialog(
            "Reset all settings to defaults?",
            isPresented: $showResetAll,
            titleVisibility: .visible
        ) {
            Button("Reset everything", role: .destructive) {
                settingsStore.resetAll()
                Haptics.warning()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Aiming settings and app preferences return to their defaults. Your loaded board is kept.")
        }
        .confirmationDialog(
            "Clear the current board?",
            isPresented: $showClearBoard,
            titleVisibility: .visible
        ) {
            Button("Clear board", role: .destructive) {
                session.resetAll()
                Haptics.warning()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The imported screenshot, detected pieces and current aim are removed from the app. Screenshots are never uploaded anywhere.")
        }
    }

    // MARK: - About

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.lime, Theme.limeDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "scope")
                        .font(.system(size: 24, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                }
                .frame(width: 56, height: 56)
                .shadow(color: Theme.lime.opacity(0.3), radius: 12, x: 0, y: 6)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Carrom Aim Guide")
                        .font(Theme.title(20))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Version \(appVersion) · \(buildNumber)")
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }

            Text("A native iPhone training aid that reads a Carrom Pool screenshot, maps the board, predicts ghost-ball collisions and shows the straightest pot. It also offers a floating auto-coach where the OS allows it.")
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Badge(text: "On-device only", tint: Theme.mint, systemImage: "lock.shield.fill")
                Badge(text: "No accounts", tint: Theme.cyan, systemImage: "person.crop.circle.badge.xmark")
                Badge(text: "No ads", tint: Theme.lime, systemImage: "hand.raised.fill")
            }
        }
        .card(padding: 18)
    }

    // MARK: - Capabilities

    private var capabilitiesCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardHeader("What it does", systemImage: "checkmark.seal.fill", tint: Theme.mint)
            capabilityRow("photo.on.rectangle.angled", "Reads a full-screen screenshot via Vision board and coin detection.")
            capabilityRow("scope", "Plans ghost-ball pots for every coin × pocket, ranked by cut angle and distance.")
            capabilityRow("point.topleft.down.to.point.bottomright.curvepath.fill", "Predicts collisions, deflections and cushion rebounds with a tested physics engine.")
            capabilityRow("hand.draw.fill", "Lets you drag the striker, coins, pockets and aim handle, then fine-tune to 0.5°.")
            capabilityRow("pip.enter", "Offers a floating PiP auto-coach on iOS 27+ using ScreenCaptureKit and Picture in Picture.")
        }
        .card(padding: 18)
    }

    // MARK: - Limitations

    private var limitationsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardHeader("What it never does", systemImage: "nosign", tint: Theme.amber)

            limitationRow(
                title: "No overlay on top of other apps",
                text: "iOS does not allow a third-party app to draw a transparent, touch-through overlay above another app. This app never claims to. Live Assistance uses the system content picker and a legal Picture-in-Picture window instead."
            )
            limitationRow(
                title: "No touches, injected input or memory reading",
                text: "There are no private APIs, no accessibility hacks, no simulated swipes and no game-state access. The PiP window only displays predictions; you still make every shot yourself."
            )
            limitationRow(
                title: "Estimates, not guarantees",
                text: "Physics uses an equal-mass, frictionless model with a single first contact per shot. Real Carrom Pool sessions have spin, varying friction, board edges and striker strength. Treat the guide as a strong training estimate."
            )
            limitationRow(
                title: "Detection needs a clear screenshot",
                text: "Glare, emote bubbles, pop-ups and unusual skins can confuse coin or board detection. Board Calibration and Edit pieces exist precisely because automatic detection is a starting point."
            )
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.blue)
                    .padding(.top, 1)
                Text("Use the guide for practice and learning angles. Competitive play may be subject to the game publisher’s fair-play rules — check them and play fairly.")
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.blue.opacity(0.08)))
        }
        .card(padding: 18)
    }

    // MARK: - Preferences

    private var preferencesCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardHeader("Preferences", systemImage: "switch.2", tint: Theme.lime)

            Toggle(isOn: $settingsStore.hapticsEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Haptic feedback")
                        .font(Theme.headline(15))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Subtle taps when selecting targets, applying shots and resetting.")
                        .font(Theme.body(13))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.lime)

            Divider().overlay(Theme.stroke)

            NavRow(
                systemImage: "slider.horizontal.3",
                title: "Aiming Settings",
                subtitle: "Line look, prediction toggles, sensitivity and pocket model",
                tint: Theme.lime
            ) {
                router.push(.aimingSettings)
            }
        }
        .card(padding: 16)
    }

    // MARK: - Data

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardHeader("Data & privacy", systemImage: "lock.fill", tint: Theme.cyan)

            Text("Screenshots are analysed on this device with Apple’s Vision framework and are never uploaded. The app stores only your aiming preferences in UserDefaults. Imported images live in memory for the current session and are discarded when you clear the board or close the app.")
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            SecondaryButton(title: "Reset all settings to defaults", systemImage: "arrow.counterclockwise", tint: Theme.amber) {
                showResetAll = true
            }
            SecondaryButton(title: "Clear current board", systemImage: "trash", tint: Theme.danger, isEnabled: session.sourceImage != nil) {
                showClearBoard = true
            }
        }
        .card(padding: 18)
    }

    private var creditsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("CREDITS & NOTICE")
                .font(Theme.caption(11))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)
            Text("Carrom Aim Guide is an independent project. Carrom Pool and Carrom are the property of their respective owners (Miniclip). This app is not affiliated with, sponsored by or endorsed by Miniclip. All screenshots and images you import remain yours.")
                .font(Theme.body(12.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Physics engine: CarromEngine local Swift package with 51 unit tests. Icons: SF Symbols.")
                .font(Theme.body(12.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 16)
    }

    // MARK: - Helpers

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }

    private var buildNumber: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    private func cardHeader(_ title: String, systemImage: String, tint: Color) -> some View {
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

    private func capabilityRow(_ systemImage: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.mint)
                .frame(width: 22)
                .padding(.top, 1)
            Text(text)
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func limitationRow(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Theme.headline(14.5))
                .foregroundStyle(Theme.textPrimary)
            Text(text)
                .font(Theme.body(13.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
