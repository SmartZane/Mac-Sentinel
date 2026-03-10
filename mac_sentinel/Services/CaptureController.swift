import AVFoundation
import Foundation

protocol CaptureControllerDelegate: AnyObject {
    func captureController(_ controller: CaptureController, didOutput frame: VideoFrame)
    func captureController(_ controller: CaptureController, didStartRecordingTo url: URL)
    func captureController(_ controller: CaptureController, didFinishRecordingTo url: URL, error: Error?)
    func captureController(_ controller: CaptureController, didFailWith error: Error)
}

final class CaptureController: NSObject, CaptureControlling {
    weak var delegate: CaptureControllerDelegate?

    private let session = AVCaptureSession()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "com.shenzhen.mac-sentinel.capture.session")
    private let outputQueue = DispatchQueue(label: "com.shenzhen.mac-sentinel.capture.output")
    private let recordingStateLock = NSLock()

    private var isConfigured = false
    private var audioInput: AVCaptureDeviceInput?
    private var recordingActive = false
    private var isFrameAnalysisEnabled = false
    private var lastAnalysisDispatchAt: Date?
    private let targetAnalysisWidth = 160
    private let targetAnalysisHeight = 90
    private let analysisDispatchInterval: TimeInterval = 0.5

    lazy var previewLayer: AVCaptureVideoPreviewLayer = {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        return layer
    }()

    func startMonitoring() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                try self.configureIfNeeded()
                self.ensureAudioInputIfAuthorized()
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            } catch {
                self.dispatchFailure(error)
            }
        }
    }

    func setFrameAnalysisEnabled(_ enabled: Bool) {
        outputQueue.async { [weak self] in
            self?.isFrameAnalysisEnabled = enabled
            if !enabled {
                self?.lastAnalysisDispatchAt = nil
            }
        }
    }

    func isRecordingActive() -> Bool {
        recordingStateLock.lock()
        defer { recordingStateLock.unlock() }
        return recordingActive
    }

    func stopMonitoring(stopRecording: Bool) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if stopRecording && self.movieOutput.isRecording {
                self.movieOutput.stopRecording()
            } else if stopRecording {
                self.setRecordingActive(false)
            }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func startRecording(to fileURL: URL) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                try self.configureIfNeeded()
                self.ensureAudioInputIfAuthorized()
                if !self.session.isRunning {
                    self.session.startRunning()
                }
                guard !self.movieOutput.isRecording else {
                    self.setRecordingActive(true)
                    return
                }
                self.movieOutput.startRecording(to: fileURL, recordingDelegate: self)
            } catch {
                self.dispatchFailure(error)
            }
        }
    }

    func stopRecording() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.movieOutput.isRecording else {
                self.setRecordingActive(false)
                return
            }
            self.movieOutput.stopRecording()
        }
    }

    private func setRecordingActive(_ active: Bool) {
        recordingStateLock.lock()
        recordingActive = active
        recordingStateLock.unlock()
    }

    private func configureIfNeeded() throws {
        guard !isConfigured else { return }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        }

        guard let device = AVCaptureDevice.default(for: .video) else {
            throw NSError(domain: "CaptureController", code: 1001, userInfo: [NSLocalizedDescriptionKey: "No camera device found"])
        }

        let input = try AVCaptureDeviceInput(device: device)
        if session.canAddInput(input) {
            session.addInput(input)
        } else {
            throw NSError(domain: "CaptureController", code: 1002, userInfo: [NSLocalizedDescriptionKey: "Unable to add camera input"])
        }

        ensureAudioInputIfAuthorized(usingExistingConfiguration: true)

        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        videoOutput.setSampleBufferDelegate(self, queue: outputQueue)

        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        } else {
            throw NSError(domain: "CaptureController", code: 1003, userInfo: [NSLocalizedDescriptionKey: "Unable to add video output"])
        }

        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
        } else {
            throw NSError(domain: "CaptureController", code: 1004, userInfo: [NSLocalizedDescriptionKey: "Unable to add movie output"])
        }

        if let connection = videoOutput.connection(with: .video),
           connection.isVideoRotationAngleSupported(0) {
            connection.videoRotationAngle = 0
        }

        isConfigured = true
    }

    private func ensureAudioInputIfAuthorized(usingExistingConfiguration: Bool = false) {
        if audioInput == nil {
            let existing = session.inputs
                .compactMap { $0 as? AVCaptureDeviceInput }
                .first { $0.device.hasMediaType(.audio) }
            if let existing {
                audioInput = existing
                return
            }
        }

        guard audioInput == nil else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        guard let audioDevice = AVCaptureDevice.default(for: .audio) else { return }

        do {
            let input = try AVCaptureDeviceInput(device: audioDevice)
            guard session.canAddInput(input) else { return }
            if usingExistingConfiguration {
                session.addInput(input)
            } else {
                session.beginConfiguration()
                session.addInput(input)
                session.commitConfiguration()
            }
            audioInput = input
        } catch {
            // Keep session available for video even if audio input setup fails.
        }
    }

    private func dispatchFailure(_ error: Error) {
        DispatchQueue.main.async {
            self.delegate?.captureController(self, didFailWith: error)
        }
    }

    private func makeFrame(from sampleBuffer: CMSampleBuffer) -> VideoFrame? {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return nil
        }

        // CMSampleBuffer timestamp is relative to capture timeline, not wall-clock time.
        // Use current wall-clock time so recording timeout logic shares the same time base.
        let date = Date()

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        if CVPixelBufferIsPlanar(pixelBuffer),
           let yPlane = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) {
            let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
            let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
            let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
            let buffer = yPlane.assumingMemoryBound(to: UInt8.self)

            let sampled = downsample(
                source: buffer,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow,
                isBGRA: false
            )
            return VideoFrame(timestamp: date, width: sampled.width, height: sampled.height, luma: sampled.pixels)
        }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return nil
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let buffer = baseAddress.assumingMemoryBound(to: UInt8.self)
        let sampled = downsample(
            source: buffer,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            isBGRA: true
        )
        return VideoFrame(timestamp: date, width: sampled.width, height: sampled.height, luma: sampled.pixels)
    }

    private func downsample(
        source: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        isBGRA: Bool
    ) -> (width: Int, height: Int, pixels: [UInt8]) {
        let stepX = max(width / targetAnalysisWidth, 1)
        let stepY = max(height / targetAnalysisHeight, 1)
        let outWidth = max(width / stepX, 1)
        let outHeight = max(height / stepY, 1)
        var luma = [UInt8]()
        luma.reserveCapacity(outWidth * outHeight)

        for y in stride(from: 0, to: height, by: stepY) {
            let row = source.advanced(by: y * bytesPerRow)
            for x in stride(from: 0, to: width, by: stepX) {
                if isBGRA {
                    let px = row.advanced(by: x * 4)
                    let b = Float(px[0])
                    let g = Float(px[1])
                    let r = Float(px[2])
                    let gray = UInt8(max(0, min(255, Int(0.114 * b + 0.587 * g + 0.299 * r))))
                    luma.append(gray)
                } else {
                    luma.append(row[x])
                }
            }
        }

        return (width: outWidth, height: outHeight, pixels: luma)
    }
}

extension CaptureController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard output === videoOutput else { return }
        guard isFrameAnalysisEnabled else { return }
        let now = Date()
        if let lastAnalysisDispatchAt,
           now.timeIntervalSince(lastAnalysisDispatchAt) < analysisDispatchInterval {
            return
        }
        lastAnalysisDispatchAt = now
        guard let frame = makeFrame(from: sampleBuffer) else { return }
        DispatchQueue.main.async {
            self.delegate?.captureController(self, didOutput: frame)
        }
    }
}

extension CaptureController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        setRecordingActive(true)
        DispatchQueue.main.async {
            self.delegate?.captureController(self, didStartRecordingTo: fileURL)
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: Error?) {
        setRecordingActive(false)
        DispatchQueue.main.async {
            self.delegate?.captureController(self, didFinishRecordingTo: outputFileURL, error: error)
        }
    }
}
