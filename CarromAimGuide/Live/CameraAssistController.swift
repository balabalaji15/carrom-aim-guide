import Foundation
import AVFoundation
import CoreMedia
import CoreVideo

/// Owns the rear-camera capture session used by Camera Assist (available on every supported iOS
/// version, unlike Screen Assist). Frames are delivered as BGRA pixel buffers on a background
/// queue, throttled to ~10 fps, and the UI renders annotated frames from the shared pipeline.
final class CameraAssistController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {

    // MARK: Callbacks (all invoked on the main queue)

    /// Called when the camera becomes unavailable or fails to configure.
    var onError: ((String) -> Void)?
    /// Called when camera permission is denied or restricted.
    var onDenied: (() -> Void)?
    /// Called once the session has started running.
    var onStarted: (() -> Void)?
    /// Called when the session has stopped running.
    var onStopped: (() -> Void)?

    /// Called on a background queue with each throttled camera frame (BGRA pixel buffer + PTS).
    var onFrame: ((CVPixelBuffer, CMTime) -> Void)?

    // MARK: Private state

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.carromguide.camera.session")
    private let outputQueue = DispatchQueue(label: "com.carromguide.camera.frames", qos: .userInitiated)
    private var isConfigured = false
    private var isStarting = false
    private var wantsRunning = false
    private let minimumFrameInterval: CFTimeInterval = 1.0 / 10.0
    private var lastForwardTime: CFTimeInterval = 0

    // MARK: - Permission

    /// Requests camera access if needed, then starts the session on success. Completion is on main.
    func requestAccessAndStart(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            wantsRunning = true
            start()
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else {
                        completion(granted)
                        return
                    }
                    if granted {
                        self.wantsRunning = true
                        self.start()
                    } else {
                        self.wantsRunning = false
                        self.onDenied?()
                    }
                    completion(granted)
                }
            }
        case .denied, .restricted:
            wantsRunning = false
            onDenied?()
            completion(false)
        @unknown default:
            wantsRunning = false
            onDenied?()
            completion(false)
        }
    }

    // MARK: - Lifecycle

    /// Configures (if needed) and starts the capture session.
    func start() {
        wantsRunning = true
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                let configured = self.configureSession()
                guard configured else {
                    DispatchQueue.main.async { [weak self] in
                        self?.onError?("The camera could not be configured on this device.")
                    }
                    return
                }
                self.isConfigured = true
            }
            guard !self.session.isRunning, !self.isStarting else { return }
            self.isStarting = true
            self.session.startRunning()
            self.isStarting = false
            let running = self.session.isRunning
            DispatchQueue.main.async { [weak self] in
                if running {
                    self?.onStarted?()
                } else {
                    self?.onError?("The camera session could not start. It may be in use by another app.")
                }
            }
        }
    }

    /// Stops the running capture session and releases the camera.
    func stop() {
        wantsRunning = false
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async { [weak self] in
                self?.onStopped?()
            }
        }
    }

    // MARK: - Configuration (runs on sessionQueue)

    private func configureSession() -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(for: .video) else {
            return false
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }

        for existing in session.inputs {
            session.removeInput(existing)
        }
        for existing in session.outputs {
            session.removeOutput(existing)
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { return false }
            session.addInput(input)
        } catch {
            return false
        }

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.setSampleBufferDelegate(self, queue: outputQueue)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)

        // Rotate portrait frames upright for both analysis and the live monitor. The rear
        // camera's sensor is landscape; 90° maps it to portrait for the default device orientation.
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        return true
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard wantsRunning,
              CMSampleBufferDataIsReady(sampleBuffer),
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastForwardTime >= minimumFrameInterval else { return }
        lastForwardTime = now

        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        onFrame?(pixelBuffer, time)
    }
}
