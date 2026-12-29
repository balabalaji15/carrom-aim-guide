import Foundation
import CoreMedia
import CoreVideo
#if canImport(ScreenCaptureKit)
@preconcurrency import ScreenCaptureKit

/// Lifecycle of a user-authorized full-display capture session.
@available(iOS 27.0, *)
enum ScreenCapturePhase: Equatable {
    /// The system content picker is on screen waiting for the user to choose what to share.
    case presentingPicker
    /// A stream is running and delivering frames.
    case capturing
    /// Capture stopped (either by the user or the system).
    case stopped
}

/// Wraps the iOS 27 ScreenCaptureKit full-display flow: present the system content-sharing picker,
/// start an `SCStream` for the filter the user picked, and forward screen sample buffers.
///
/// Only content the person explicitly selects in the system picker is captured, and only while
/// this object holds an active stream. Capture keeps running in the background when the app is
/// sent to the background because the app declares the `screen-capture` background mode, which is
/// what makes the PiP auto-coach useful while another app is in the foreground.
@available(iOS 27.0, *)
final class ScreenCaptureController: NSObject, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {

    // MARK: Callbacks

    /// Called on a background queue with each throttled screen frame (BGRA pixel buffer + PTS).
    var onFrame: ((CVPixelBuffer, CMTime) -> Void)?
    /// Called on the main queue when the capture phase changes.
    var onPhase: ((ScreenCapturePhase) -> Void)?
    /// Called on the main queue with a user-presentable error message.
    var onError: ((String) -> Void)?

    // MARK: Private state

    private let picker = SCContentSharingPicker.shared
    private let sampleQueue = DispatchQueue(label: "com.carromguide.screen.samples", qos: .userInitiated)
    private let pickerQueue = DispatchQueue(label: "com.carromguide.screen.picker")
    private var stream: SCStream?
    private var isPickerActive = false
    /// Minimum interval between forwarded frames (~15 fps). Analysis and compositing throttle further.
    private let minimumFrameInterval: CFTimeInterval = 1.0 / 15.0
    private var lastForwardTime: CFTimeInterval = 0

    // MARK: - Public API

    /// Presents the system picker for full-display capture. Must be called on the main thread.
    func start() {
        guard stream == nil else { return }

        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false
        picker.defaultConfiguration = configuration

        if !picker.isActive {
            picker.add(self)
            picker.isActive = true
            isPickerActive = true
        }
        onPhase?(.presentingPicker)
        picker.present()
    }

    /// Stops capture, deactivates the picker and releases the stream.
    func stop() {
        Task { @MainActor [weak self] in
            await self?.stopInternal()
        }
    }

    // MARK: - Stream lifecycle

    @MainActor
    private func startCapture(with filter: SCContentFilter) async {
        await tearDownStream()

        do {
            let configuration = SCStreamConfiguration()
            // The guide is visual only — never capture system or microphone audio.
            configuration.capturesAudio = false

            let newStream = SCStream(filter: filter, configuration: configuration, delegate: self)
            try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
            try await newStream.startCapture()
            stream = newStream
            lastForwardTime = 0
            onPhase?(.capturing)
        } catch {
            stream = nil
            onError?("Screen capture could not start: \(error.localizedDescription)")
            onPhase?(.stopped)
        }
    }

    @MainActor
    private func tearDownStream() async {
        guard let existing = stream else { return }
        stream = nil
        try? await existing.stopCapture()
    }

    @MainActor
    private func stopInternal() async {
        await tearDownStream()
        if isPickerActive {
            picker.isActive = false
            picker.remove(self)
            isPickerActive = false
        }
        onPhase?(.stopped)
    }

    // MARK: - SCContentSharingPickerObserver

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor [weak self] in
            await self?.startCapture(with: filter)
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        // The user dismissed the picker without choosing content. If a stream is already
        // running (they were editing the selection), keep it; otherwise report that we stopped.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.stream == nil {
                self.onPhase?(.stopped)
            }
        }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.onError?("The system picker could not open: \(error.localizedDescription)")
            self?.onPhase?(.stopped)
        }
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer),
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastForwardTime >= minimumFrameInterval else { return }
        lastForwardTime = now

        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        onFrame?(pixelBuffer, time)
    }

    // MARK: - SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stream = nil
            self.onError?("Screen capture stopped: \(error.localizedDescription)")
            self.onPhase?(.stopped)
        }
    }
}
#endif
