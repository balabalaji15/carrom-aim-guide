import SwiftUI
import PhotosUI
import UIKit
import CarromEngine

struct ImportView: View {
    @EnvironmentObject private var session: AimSession
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var router: AppRouter

    @State private var pickerItem: PhotosPickerItem?
    @State private var isLoadingPhoto = false
    @State private var errorMessage: String?

    private var canPaste: Bool { UIPasteboard.general.hasImages }

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ScreenHeader(
                        eyebrow: "Step 1",
                        title: "Import Screenshot",
                        subtitle: "Use a full-screen screenshot taken at the start of your turn, while the striker, aim line and all coins are visible."
                    )

                    sourceCard

                    if let errorMessage {
                        HintChip(text: errorMessage, systemImage: "exclamationmark.triangle.fill")
                    }

                    if session.sourceImage != nil {
                        currentImageCard
                    }

                    tipsCard
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Import")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            loadPhoto(newItem)
        }
    }

    // MARK: - Source card

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("CHOOSE A SOURCE")
                .font(Theme.caption(11))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)

            PhotosPicker(selection: $pickerItem, matching: .images) {
                HStack(spacing: 8) {
                    if isLoadingPhoto {
                        ProgressView()
                            .tint(Theme.ink)
                    } else {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 15, weight: .bold))
                    }
                    Text(isLoadingPhoto ? "Loading photo…" : "Choose from Photos")
                        .font(Theme.headline(16))
                }
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.lime, Theme.limeDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                )
                .shadow(color: Theme.lime.opacity(0.25), radius: 16, x: 0, y: 8)
            }
            .disabled(isLoadingPhoto)
            .opacity(isLoadingPhoto ? 0.75 : 1)

            HStack(spacing: 10) {
                SecondaryButton(title: "Paste screenshot", systemImage: "doc.on.clipboard", isEnabled: canPaste) {
                    pasteFromClipboard()
                }
                SecondaryButton(title: "Demo board", systemImage: "sparkles") {
                    loadDemo()
                }
            }

            HintChip(text: "Tip: you can also copy a screenshot in Photos, then tap Paste screenshot here. Everything stays on your iPhone.")
        }
        .card(padding: 18)
    }

    // MARK: - Current image

    private var currentImageCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CURRENT IMAGE")
                        .font(Theme.caption(11))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textTertiary)
                    Text(session.sourceLabel)
                        .font(Theme.headline(16))
                        .foregroundStyle(Theme.textPrimary)
                }
                Spacer()
                if session.isDetecting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small).tint(Theme.lime)
                        Text("Analysing")
                            .font(Theme.caption(11))
                            .foregroundStyle(Theme.lime)
                    }
                } else {
                    Badge(text: session.boardDetectionSource, tint: session.boardDetectionSource.contains("Default") || session.boardDetectionSource.contains("missed") ? Theme.amber : Theme.lime)
                }
            }

            if let image = session.sourceImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
            }

            HStack(spacing: 10) {
                InfoMiniTile(title: "PIECES", value: session.isDetecting ? "…" : "\(session.coins.count) + striker")
                InfoMiniTile(title: "CORNER QUAD", value: session.isDetecting ? "…" : (session.quad == nil ? "None" : "Ready"))
            }

            if !session.isDetecting {
                if !session.detectionWarnings.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(session.detectionWarnings, id: \.self) { warning in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Theme.amber)
                                    .padding(.top, 1)
                                Text(warning)
                                    .font(Theme.body(13))
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.amber.opacity(0.08)))
                }

                VStack(spacing: 10) {
                    PrimaryButton(title: "Open Aim Assistant", systemImage: "scope") {
                        router.push(.assistant)
                    }
                    HStack(spacing: 10) {
                        SecondaryButton(title: "Calibrate board", systemImage: "viewfinder") {
                            router.push(.calibration)
                        }
                        SecondaryButton(title: "Re-detect", systemImage: "arrow.clockwise") {
                            session.redetect(settings: settingsStore.settings)
                            Haptics.tap()
                        }
                    }
                }
            }
        }
        .card(padding: 18)
    }

    // MARK: - Tips

    private var tipsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("FOR THE CLEANEST DETECTION")
                .font(Theme.caption(11))
                .tracking(1.2)
                .foregroundStyle(Theme.textTertiary)
            tipRow(number: 1, text: "Take the screenshot on the aiming screen — before you flick — with the striker and every coin visible.")
            tipRow(number: 2, text: "Avoid screenshots with pop-ups, reward overlays or emote bubbles covering the board.")
            tipRow(number: 3, text: "After import, check the corner frame in Board Calibration and nudge corners onto the playing surface.")
            tipRow(number: 4, text: "If a coin is missed or mislabelled, open Edit pieces in the Aim Assistant to fix it in seconds.")
        }
        .card(padding: 18)
    }

    private func tipRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(Theme.caption(12))
                .foregroundStyle(Theme.ink)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Theme.lime))
            Text(text)
                .font(Theme.body(14))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
    }

    // MARK: - Actions

    private func loadPhoto(_ item: PhotosPickerItem) {
        isLoadingPhoto = true
        errorMessage = nil
        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = ImageUtilities.decode(data) else {
                    await MainActor.run {
                        isLoadingPhoto = false
                        errorMessage = "That photo could not be decoded. Try a PNG or JPEG screenshot."
                        pickerItem = nil
                    }
                    return
                }
                await MainActor.run {
                    isLoadingPhoto = false
                    pickerItem = nil
                    session.loadImage(image, source: "Photos screenshot", settings: settingsStore.settings)
                    Haptics.success()
                    router.push(.assistant)
                }
            } catch {
                await MainActor.run {
                    isLoadingPhoto = false
                    pickerItem = nil
                    errorMessage = "Couldn't load that photo. \(error.localizedDescription)"
                }
            }
        }
    }

    private func pasteFromClipboard() {
        errorMessage = nil
        guard UIPasteboard.general.hasImages, let image = UIPasteboard.general.image else {
            errorMessage = "No image found on the clipboard. Copy a screenshot first, then try again."
            Haptics.warning()
            return
        }
        session.loadImage(image, source: "Pasted screenshot", settings: settingsStore.settings)
        Haptics.success()
        router.push(.assistant)
    }

    private func loadDemo() {
        errorMessage = nil
        session.loadDemoBoard(settings: settingsStore.settings)
        Haptics.success()
        router.push(.assistant)
    }
}

/// Small labelled tile used inside the import summary.
struct InfoMiniTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Theme.caption(10))
                .tracking(0.9)
                .foregroundStyle(Theme.textTertiary)
            Text(value)
                .font(Theme.headline(15))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceHigh))
    }
}
