import Foundation
import UIKit
import Combine
import AVFoundation
import CarromEngine

/// The two supported live-assistance routes.
enum LiveAssistMode: String, CaseIterable, Identifiable {
    /// iOS 27+: user-authorized full-display capture via ScreenCaptureKit + floating PiP guide.
    case screen
    /// Any supported iOS version: rear camera films a board (real or another screen); annotated
    /// frames appear in-app.
    case camera

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screen: return "Screen Assist"
        case .camera: return "Camera Assist"
        }
    }
}

enum LiveAssistStatus: Equatable {
    case idle
    case starting
    case running
    case failed
}

/// Coordinates the live-assistance pipeline:
/// capture (screen or camera) → throttled Vision analysis + auto-coach → throttled annotated
/// compositing → in-app monitor and (for Screen Assist) the floating PiP window.
///
/// Threading: published state and all controllers/PiP calls live on the main thread. Frames are
/// processed on one serial queue; its latest analysis is published back to main with a token so
/// callbacks from an ended session are ignored.
final class LiveAssistModel: ObservableObject {

    // MARK: - Published UI state (main thread)

    @Published var mode: LiveAssistMode = .screen
    @Published private(set) var status: LiveAssistStatus = .idle
    @Published private(set) var statusMessage: String = "Pick a mode and tap start when you are ready."
    @Published private(set) var errorMessage: String?
    @Published private(set) var recommendations: [ShotRecommendation] = []
    @Published private(set) var summaryText: String = ""
    @Published private(set) var pieceCount: Int = 0
    @Published private(set) var boardDetected: Bool = false
    @Published private(set) var isBoardLocked: Bool = false
    @Published private(set) var analysisCount: Int = 0
    @Published private(set) var cameraDenied: Bool = false
    /// Aspect ratio (width / height) of the live frames, used to size the monitor.
    @Published private(set) var previewAspect: Double = 9.0 / 16.0

    // Mirrored PiP state so the view only needs to observe this model.
    @Published private(set) var pipActive: Bool = false
    @Published private(set) var pipPossible: Bool = false
    @Published private(set) var pipError: String?

    // MARK: - Sub-components

    let pipManager = PiPManager()

    /// Screen Assist controller (`ScreenCaptureController`, iOS 27+), stored as `AnyObject` so this
    /// type itself stays available on iOS 17.
    private var screenController: AnyObject?
    private var cameraController: CameraAssistController?
    private let compositor = FrameCompositor()
    private var pipCancellables: Set<AnyCancellable> = []

    // MARK: - Pipeline state

    private let processingQueue = DispatchQueue(label: "com.carromguide.live.pipeline", qos: .userInitiated)
    private let analysisQueue = DispatchQueue(label: "com.carromguide.live.analysis", qos: .utility)
    private let stateLock = NSLock()
    private var settingsSnapshot = AimSettings()
    /// Invalidates callbacks from a previous session. Main thread only.
    private var runToken = UUID()
    /// Token of the session currently allowed to process frames. Processing queue only.
    private var pipelineToken: UUID?

    // Protected by stateLock so camera frames never pile up behind Vision or compositing.
    private var isAnalyzing = false
    private var isCompositing = false
    private var lockedQuadNormalized: BoardQuad?

    // Processing-queue-only state.
    private var latestAnalysis: LiveAnalysisResult?
    private var lastAnalysisTime: CFTimeInterval = 0
    private var lastCompositeTime: CFTimeInterval = 0
    private var lastPreviewPublishTime: CFTimeInterval = 0

    // Main-thread-only state.
    private var hasMonitorImage = false

    // Timing (decoupled so live preview stays ~24 fps while Vision updates smoothly in background)
    private let analysisInterval: CFTimeInterval = 0.25         // ≈ 4 analyses per second (non-blocking)
    private let compositeInterval: CFTimeInterval = 1.0 / 24.0  // ≈ 24 composited frames per second
    private let previewInterval: CFTimeInterval = 1.0 / 24.0    // ≈ 24 monitor refreshes per second

    // MARK: - Init

    init() {
        // Forward PiP manager state changes onto this model's published properties.
        pipManager.$isActive
            .receive(on: RunLoop.main)
            .sink { [weak self] value in self?.pipActive = value }
            .store(in: &pipCancellables)
        pipManager.$isPossible
            .receive(on: RunLoop.main)
            .sink { [weak self] value in self?.pipPossible = value }
            .store(in: &pipCancellables)
        pipManager.$lastError
            .receive(on: RunLoop.main)
            .sink { [weak self] value in self?.pipError = value }
            .store(in: &pipCancellables)
    }

    // MARK: - Settings

    /// Supplies the latest aiming settings to the pipeline. Safe to call at any time.
    func updateSettings(_ settings: AimSettings) {
        stateLock.lock()
        settingsSnapshot = settings.sanitized()
        stateLock.unlock()
    }

    private func currentSettings() -> AimSettings {
        stateLock.lock()
        defer { stateLock.unlock() }
        return settingsSnapshot
    }

    // MARK: - Session lifecycle

    /// Starts a live session in the given mode, ending any previous session first.
    func start(mode: LiveAssistMode) {
        stop()
        self.mode = mode
        let token = UUID()
        runToken = token

        errorMessage = nil
        cameraDenied = false
        recommendations = []
        summaryText = ""
        pieceCount = 0
        boardDetected = false
        analysisCount = 0
        hasMonitorImage = false
        pipManager.updateSourceImage(nil)

        processingQueue.async { [weak self] in
            self?.resetPipeline(token: token)
        }

        switch mode {
        case .screen:
            startScreenAssist(token: token)
        case .camera:
            startCameraAssist(token: token)
        }
    }

    /// Ends the current session, stops capture and PiP, and clears live results.
    func stop() {
        // Invalidate every in-flight callback from the previous session.
        let token = UUID()
        runToken = token

        #if canImport(ScreenCaptureKit)
        if #available(iOS 27.0, *), let controller = screenController as? ScreenCaptureController {
            controller.stop()
        }
        #endif
        screenController = nil
        cameraController?.stop()
        cameraController = nil

        pipManager.stop()
        pipManager.updateSourceImage(nil)
        hasMonitorImage = false

        processingQueue.async { [weak self] in
            self?.resetPipeline(token: token)
        }

        let wasActive = (status == .starting || status == .running || status == .failed)
        status = .idle
        errorMessage = nil
        cameraDenied = false
        recommendations = []
        summaryText = ""
        pieceCount = 0
        boardDetected = false
        analysisCount = 0
        if wasActive {
            statusMessage = "Session ended. Tap start to begin again."
        }
    }

    // MARK: - Starting each mode

    private func startScreenAssist(token: UUID) {
        #if canImport(ScreenCaptureKit)
        guard #available(iOS 27.0, *) else {
            status = .failed
            errorMessage = "Screen Assist needs iOS 27 or later on this device. Use Camera Assist instead."
            statusMessage = "Screen Assist unavailable."
            return
        }
        guard PiPManager.isSupported else {
            status = .failed
            errorMessage = "Picture in Picture is not supported on this device, so the floating guide cannot be shown."
            statusMessage = "Screen Assist unavailable."
            return
        }

        let controller = ScreenCaptureController()
        screenController = controller
        controller.onFrame = { [weak self] pixelBuffer, _ in
            self?.receiveFrame(pixelBuffer, token: token)
        }
        controller.onPhase = { [weak self] phase in
            self?.handleScreenPhase(phase, token: token)
        }
        controller.onError = { [weak self] message in
            self?.handleScreenError(message, token: token)
        }

        status = .starting
        statusMessage = "Opening the system content picker…"
        _ = pipManager.prepareIfNeeded()
        controller.start()
        #else
        status = .failed
        errorMessage = "Screen Assist requires the iOS 27 SDK (ScreenCaptureKit), which is not included in this build. Use Camera Assist instead."
        statusMessage = "Screen Assist unavailable."
        #endif
    }

    private func startCameraAssist(token: UUID) {
        status = .starting
        statusMessage = "Requesting camera access…"

        let controller = CameraAssistController()
        cameraController = controller

        controller.onFrame = { [weak self] pixelBuffer, _ in
            self?.receiveFrame(pixelBuffer, token: token)
        }
        controller.onError = { [weak self] message in
            DispatchQueue.main.async {
                guard let self, self.runToken == token else { return }
                self.errorMessage = message
                self.status = .failed
                self.statusMessage = "Camera Assist couldn't start."
            }
        }
        controller.onDenied = { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.runToken == token else { return }
                self.cameraDenied = true
                self.errorMessage = "Camera access is off for this app. Enable it in Settings, or use Screen Assist on iOS 27+."
                self.status = .failed
                self.statusMessage = "Camera access is needed."
            }
        }
        controller.onStarted = { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.runToken == token else { return }
                if self.status == .starting {
                    self.status = .running
                    self.errorMessage = nil
                    self.statusMessage = "Camera Assist is live — point the camera at the board, or at another screen running the game."
                }
            }
        }
        controller.onStopped = { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.runToken == token else { return }
                if self.status == .running || self.status == .starting {
                    self.status = .idle
                    self.statusMessage = "Camera Assist stopped."
                }
            }
        }

        controller.requestAccessAndStart { _ in }
    }

    // MARK: - Screen capture callbacks

    #if canImport(ScreenCaptureKit)
    @available(iOS 27.0, *)
    private func handleScreenPhase(_ phase: ScreenCapturePhase, token: UUID) {
        guard runToken == token else { return }
        switch phase {
        case .presentingPicker:
            status = .starting
            statusMessage = "In the system picker, choose the app window or full screen to share. Nothing is captured until you confirm."
        case .capturing:
            status = .running
            errorMessage = nil
            statusMessage = "Screen Assist is live. Switch to Carrom Pool — the floating PiP window stays above it and shows the best pot as you line up."
            pipManager.updateContentAspect(previewAspect)
            pipManager.startIfPossible()
        case .stopped:
            if status == .running || status == .starting {
                status = .idle
                statusMessage = "Screen sharing ended. Tap start to choose content again."
            }
        }
    }
    #endif

    private func handleScreenError(_ message: String, token: UUID) {
        guard runToken == token else { return }
        errorMessage = message
        if status != .running {
            status = .failed
            statusMessage = "Screen Assist couldn't start."
        }
    }

    // MARK: - Frame pipeline

    /// Called from a capture callback on a background queue. Drops frames immediately if busy
    /// so latency stays minimal and live video never builds up a backlog.
    private func receiveFrame(_ pixelBuffer: CVPixelBuffer, token: UUID) {
        stateLock.lock()
        let busy = isCompositing
        if !busy { isCompositing = true }
        stateLock.unlock()
        guard !busy else { return }

        processingQueue.async { [weak self] in
            defer {
                self?.stateLock.lock()
                self?.isCompositing = false
                self?.stateLock.unlock()
            }
            self?.processFrame(pixelBuffer, token: token)
        }
    }

    /// Processing queue only.
    private func resetPipeline(token: UUID) {
        pipelineToken = token
        latestAnalysis = nil
        lastAnalysisTime = 0
        lastCompositeTime = 0
        lastPreviewPublishTime = 0
        stateLock.lock()
        isAnalyzing = false
        isCompositing = false
        lockedQuadNormalized = nil
        stateLock.unlock()
        DispatchQueue.main.async { [weak self] in
            self?.isBoardLocked = false
        }
    }

    /// Freezes the currently detected board outline so Live Assist tracks only coins & striker
    /// inside that exact board region (faster and stops the outline from jumping around).
    func toggleBoardLock() {
        if isBoardLocked {
            stateLock.lock()
            lockedQuadNormalized = nil
            stateLock.unlock()
            isBoardLocked = false
            statusMessage = "Board unlocked — searching for the full board again."
        } else {
            processingQueue.async { [weak self] in
                guard let self, let quad = self.latestAnalysis?.quadNormalized else { return }
                self.stateLock.lock()
                self.lockedQuadNormalized = quad
                self.stateLock.unlock()
                DispatchQueue.main.async { [weak self] in
                    self?.isBoardLocked = true
                    self?.statusMessage = "Board locked — tracking coins inside this locked board live."
                }
            }
        }
    }

    /// Processing queue only.
    private func processFrame(_ pixelBuffer: CVPixelBuffer, token: UUID) {
        guard pipelineToken == token else { return }
        let settings = currentSettings()
        let now = CFAbsoluteTimeGetCurrent()

        // 1. Trigger Vision analysis asynchronously on analysisQueue so it never stalls the video preview.
        if latestAnalysis == nil || now - lastAnalysisTime >= analysisInterval {
            stateLock.lock()
            let canAnalyze = !isAnalyzing
            if canAnalyze { isAnalyzing = true }
            stateLock.unlock()

            if canAnalyze {
                lastAnalysisTime = now
                let previous = latestAnalysis
                stateLock.lock()
                let locked = lockedQuadNormalized
                stateLock.unlock()
                analysisQueue.async { [weak self] in
                    let result = FrameAnalyzer.analyze(
                        pixelBuffer: pixelBuffer,
                        settings: settings,
                        previous: previous,
                        lockedQuadNormalized: locked
                    )
                    self?.processingQueue.async { [weak self] in
                        guard let self, self.pipelineToken == token else { return }
                        self.latestAnalysis = result
                        DispatchQueue.main.async { [weak self] in
                            self?.publishAnalysis(result, token: token)
                        }
                    }
                    self?.stateLock.lock()
                    self?.isAnalyzing = false
                    self?.stateLock.unlock()
                }
            }
        }

        // 2. Compositing (≈ 24 fps): draw the latest guide onto the live frame without blocking.
        let analysis = latestAnalysis ?? .empty
        guard now - lastCompositeTime >= compositeInterval else { return }
        lastCompositeTime = now
        let needsPixelBuffer = (mode == .screen)
        guard let output = compositor.composite(
            frame: pixelBuffer,
            analysis: analysis,
            settings: settings,
            includePixelBuffer: needsPixelBuffer
        ) else { return }

        let publishPreview = now - lastPreviewPublishTime >= previewInterval
        if publishPreview {
            lastPreviewPublishTime = now
        }

        DispatchQueue.main.async { [weak self] in
            guard let self, self.runToken == token else { return }
            if publishPreview || !self.hasMonitorImage {
                self.hasMonitorImage = true
                self.pipManager.updateSourceImage(output.image)
            }
            if analysis.aspect > 0, abs(self.previewAspect - analysis.aspect) > 0.01 {
                self.previewAspect = analysis.aspect
                if self.mode == .screen {
                    self.pipManager.updateContentAspect(analysis.aspect)
                }
            }
            // Screen Assist streams the annotated frame into the floating PiP window. Camera
            // Assist renders to the in-app monitor only.
            if self.mode == .screen, self.status == .running, let buffer = output.pixelBuffer {
                self.pipManager.enqueue(pixelBuffer: buffer)
            }
        }
    }

    /// Main thread only.
    private func publishAnalysis(_ result: LiveAnalysisResult, token: UUID) {
        guard runToken == token else { return }
        let wasBoardKnown = boardDetected || pieceCount > 0
        boardDetected = result.boardDetected || result.quadNormalized != nil
        pieceCount = result.pieces.count
        recommendations = result.recommendations
        summaryText = result.summary
        analysisCount += 1

        // If analysis starts producing results while the camera is still "starting", reflect it.
        if status == .starting, result.quadNormalized != nil || !result.pieces.isEmpty {
            status = .running
            errorMessage = nil
            if mode == .camera {
                statusMessage = "Camera Assist is live — point the camera at the board, or at another screen running the game."
            }
        } else if wasBoardKnown == false && boardDetected {
            Haptics.select()
        }
    }
}
