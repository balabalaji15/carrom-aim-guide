import UIKit
import AVKit
import AVFoundation
import Combine
import CoreMedia
import CoreVideo

/// A view backed by `AVSampleBufferDisplayLayer`, used as the content view that floats inside the
/// Picture-in-Picture window. Frames are enqueued directly from the compositor.
final class PiPDisplayView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

    var displayLayer: AVSampleBufferDisplayLayer {
        // `layerClass` guarantees the type.
        layer as! AVSampleBufferDisplayLayer
    }
}

/// The in-app view that anchors the PiP transition and doubles as the live guide monitor.
final class PiPSourceContainerView: UIView {
    let imageView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .black
        imageView.frame = bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(imageView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Manages the floating Picture-in-Picture "auto-coach" window.
///
/// The PiP window uses the video-call content source, so it shows the annotated live feed produced
/// by `FrameCompositor` in a floating window above other apps. The PiP window is view-only: iOS
/// gives third-party apps no way to receive touches inside it, and this app does not need any.
///
/// Start it only while a camera or screen capture is producing frames. Stop it when live
/// assistance ends. All methods are expected to be called on the main thread.
final class PiPManager: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {

    // MARK: Published state

    @Published private(set) var isActive = false
    @Published private(set) var isPossible = false
    @Published private(set) var lastError: String?

    /// Anchor view for the PiP transition; also displays the latest annotated frame in-app.
    let sourceContainer = PiPSourceContainerView()

    // MARK: Private state

    private let contentViewController = AVPictureInPictureVideoCallViewController()
    private var displayView: PiPDisplayView?
    private var controller: AVPictureInPictureController?
    private var timebase: CMTimebase?
    private var didPrepare = false
    private var wantsToStart = false
    private var possibleObservation: NSKeyValueObservation?
    /// Frame aspect ratio (width / height); updated from the latest composited frame.
    private var currentAspect: Double = 9.0 / 16.0
    private var lastEnqueueTime: CFTimeInterval = 0
    private let minimumEnqueueInterval: CFTimeInterval = 1.0 / 12.0

    /// Whether Picture in Picture can be used at all on this device.
    static var isSupported: Bool {
        AVPictureInPictureController.isPictureInPictureSupported()
    }

    // MARK: - Setup

    /// Creates the PiP controller once. Returns `false` when PiP is unavailable.
    @discardableResult
    func prepareIfNeeded() -> Bool {
        if didPrepare { return controller != nil }
        didPrepare = true

        guard Self.isSupported else {
            lastError = "Picture in Picture is not supported on this device."
            isPossible = false
            return false
        }

        let minHeight: Double = 240
        let maxHeight: Double = 720
        let initialHeight = min(maxHeight, max(minHeight, (360 / currentAspect).rounded()))
        let initialSize = CGSize(width: 360, height: CGFloat(initialHeight))
        let view = PiPDisplayView(frame: CGRect(origin: .zero, size: initialSize))
        view.backgroundColor = .black
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let displayLayer = view.displayLayer
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.black.cgColor
        displayLayer.isHidden = false

        // A host-clock timebase drives frame timestamps. Frames are also tagged
        // "display immediately" so latency stays minimal.
        var createdTimebase: CMTimebase?
        let status = CMTimebaseCreateWithMasterClock(
            allocator: kCFAllocatorDefault,
            masterClock: CMClockGetHostTimeClock(),
            timebaseOut: &createdTimebase
        )
        if status == noErr, let createdTimebase {
            CMTimebaseSetRate(createdTimebase, rate: 1.0)
            displayLayer.controlTimebase = createdTimebase
            timebase = createdTimebase
        }

        contentViewController.view = view
        contentViewController.preferredContentSize = initialSize
        displayView = view

        let source = AVPictureInPictureController.ContentSource(
            activeVideoCallSourceView: sourceContainer,
            contentViewController: contentViewController
        )
        let pipController = AVPictureInPictureController(contentSource: source)
        pipController.delegate = self
        pipController.canStartPictureInPictureAutomaticallyFromInline = true
        controller = pipController

        isPossible = pipController.isPictureInPicturePossible
        possibleObservation = pipController.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] observed, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isPossible = observed.isPictureInPicturePossible
                if observed.isPictureInPicturePossible, self.wantsToStart, !observed.isPictureInPictureActive, !self.isActive {
                    observed.startPictureInPicture()
                }
            }
        }
        return true
    }

    // MARK: - Control

    /// Asks iOS to show (or keep) the floating PiP window. If the system isn't ready yet, the
    /// controller starts as soon as `isPictureInPicturePossible` becomes true.
    func startIfPossible() {
        guard prepareIfNeeded(), let controller else { return }
        wantsToStart = true
        lastError = nil
        activateAudioSession()

        if controller.isPictureInPictureActive { return }
        if controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
        }

        // If PiP still cannot start a few seconds later, explain what is happening without
        // stopping the in-app monitor. A successful start clears this message.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self, !self.isActive, self.wantsToStart, self.lastError == nil else { return }
            self.lastError = "Floating PiP is not ready yet. Keep this screen open — the live guide is still shown in the monitor below."
        }
    }

    /// Stops the PiP window (if active) and cancels any pending automatic start.
    func stop() {
        wantsToStart = false
        if let controller, controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        }
        deactivateAudioSession()
    }

    // MARK: - Audio session

    /// Picture in Picture needs an active playback audio session to keep running while the app is
    /// in the background. The guide is silent, so the session mixes with the game's own audio.
    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // Not fatal: PiP still works in the foreground; background PiP may be limited.
            lastError = "Audio session unavailable: \(error.localizedDescription)"
        }
    }

    private func deactivateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// Updates the PiP window's preferred aspect ratio from the first composited frame.
    func updateContentAspect(_ aspect: Double) {
        guard aspect.isFinite, aspect > 0.15, aspect < 6 else { return }
        let clamped = min(max(aspect, 0.4), 2.2)
        guard abs(clamped - currentAspect) > 0.02 else { return }
        currentAspect = clamped
        let width: CGFloat = 360
        let minHeight: CGFloat = 220
        let maxHeight: CGFloat = 720
        let height = min(maxHeight, max(minHeight, (width / CGFloat(clamped)).rounded()))
        contentViewController.preferredContentSize = CGSize(width: width, height: height)
    }

    // MARK: - Frames

    /// Shows the annotated frame in the in-app monitor and the PiP anchor view.
    func updateSourceImage(_ image: UIImage?) {
        sourceContainer.imageView.image = image
    }

    /// Enqueues a composited BGRA pixel buffer on the PiP display layer. Call on the main thread.
    func enqueue(pixelBuffer: CVPixelBuffer) {
        guard let displayView, let timebase else { return }
        let layer = displayView.displayLayer

        if layer.status == .failed {
            layer.flush()
        }

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastEnqueueTime >= minimumEnqueueInterval else { return }
        lastEnqueueTime = now

        let presentationTime = CMTimebaseGetTime(timebase)
        guard let sampleBuffer = Self.makeSampleBuffer(pixelBuffer: pixelBuffer, presentationTime: presentationTime) else {
            return
        }
        layer.enqueue(sampleBuffer)
    }

    // MARK: - Sample buffer creation

    private static func makeSampleBuffer(pixelBuffer: CVPixelBuffer, presentationTime: CMTime) -> CMSampleBuffer? {
        var formatDescription: CMVideoFormatDescription?
        let formatStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        )
        guard formatStatus == noErr, let formatDescription else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard status == noErr, let sampleBuffer else { return nil }

        // Show every frame immediately instead of letting the layer time-align them.
        CMSetAttachment(
            sampleBuffer,
            key: kCMSampleAttachmentKey_DisplayImmediately,
            value: kCFBooleanTrue,
            attachmentMode: kCMAttachmentMode_ShouldPropagate
        )
        return sampleBuffer
    }

    // MARK: - AVPictureInPictureControllerDelegate

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        onMain { [weak self] in
            self?.isActive = true
            self?.lastError = nil
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        onMain { [weak self] in
            guard let self else { return }
            self.isActive = false
            // If the user closed the PiP window, do not immediately re-open it from the
            // "possible" KVO callback; they can start again from the Live Assistance screen.
            self.wantsToStart = false
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        onMain { [weak self] in
            guard let self else { return }
            self.isActive = false
            self.wantsToStart = false
            self.lastError = "Floating PiP couldn't start: \(error.localizedDescription)"
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
