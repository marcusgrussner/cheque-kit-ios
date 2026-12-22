#if os(iOS)
    import AVFoundation
    import CoreGraphics
    import Foundation

    /// Delivers the back camera's frames, at the smallest size the reader can read, as ADR-0005 requires.
    ///
    /// Frames come in the camera sensor's own landscape orientation, so no frame is rotated: the cheque reads upright
    /// when the phone is held sideways with its top to the left. A frame the reader has no time for is dropped by the
    /// camera itself. Asking for camera permission is the host app's: without it, no frame arrives.
    @_spi(Experimental) public final class CameraFrameSource: FrameSource, @unchecked Sendable {
        /// The reason the camera could not be set up.
        public enum SetupError: Error, Hashable {
            /// The device has no back camera.
            case cameraUnavailable
            /// The back camera has no format whose frames are large enough to read.
            case unsupported
            /// The camera could not be configured.
            case configurationFailed
        }

        /// The capture session, for a preview of what the camera sees.
        public let session = AVCaptureSession()

        private let sessionQueue = DispatchQueue(label: "ChequeKit.CameraFrameSource.session")
        private let forwarder = FrameForwarder()

        /// Sets up the back camera at the smallest frame size the reader can read.
        ///
        /// - Throws: ``SetupError/cameraUnavailable`` without a back camera, ``SetupError/unsupported`` when its frames
        ///   are too small to read, as on the simulator or a device that does not record 4K video, or
        ///   ``SetupError/configurationFailed`` when the camera cannot be configured.
        public init() throws(SetupError) {
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
                throw .cameraUnavailable
            }
            guard let format = Self.readableFormat(of: camera) else { throw .unsupported }
            guard let input = try? AVCaptureDeviceInput(device: camera) else { throw .configurationFailed }

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(forwarder, queue: DispatchQueue(label: "ChequeKit.CameraFrameSource.video"))

            session.beginConfiguration()
            defer { session.commitConfiguration() }
            session.sessionPreset = .inputPriority
            guard session.canAddInput(input), session.canAddOutput(output) else { throw .configurationFailed }
            session.addInput(input)
            session.addOutput(output)
            do {
                try Self.configure(camera, format: format)
            } catch {
                throw .configurationFailed
            }
            if let connection = output.connection(with: .video) {
                Self.keepSensorOrientation(connection)
            }
        }

        /// Starts the camera and delivers each frame through `deliver`, on the camera's video queue.
        ///
        /// The camera starts on a queue of its own, as starting it blocks, so this returns at once.
        public func start(delivering deliver: @escaping @Sendable (CGImage) -> Void) {
            forwarder.deliver = deliver
            sessionQueue.async { self.session.startRunning() }
        }

        /// Stops delivering frames and stops the camera.
        public func stop() {
            forwarder.deliver = nil
            sessionQueue.async { self.session.stopRunning() }
        }

        // MARK: - Configuration

        /// The camera's format at the smallest readable frame size, preferring one that films at 30 frames a second.
        private static func readableFormat(of camera: AVCaptureDevice) -> AVCaptureDevice.Format? {
            let dimensions = camera.formats.map { CMVideoFormatDescriptionGetDimensions($0.formatDescription) }
            guard let size = CaptureSupport.smallestReadable(among: dimensions) else { return nil }
            let candidates = camera.formats.filter {
                let candidate = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
                return candidate.width == size.width && candidate.height == size.height
            }
            return candidates.first { $0.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 30 } }
                ?? candidates.first
        }

        private static func configure(_ camera: AVCaptureDevice, format: AVCaptureDevice.Format) throws {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }
            camera.activeFormat = format
            // Set after the format, which resets it. In dim light the camera raises the ISO instead, so frames get
            // noisier rather than smeared.
            camera.activeMaxExposureDuration = CaptureSupport.exposureLimit(
                shortest: format.minExposureDuration, longest: format.maxExposureDuration)
            if camera.isFocusModeSupported(.continuousAutoFocus) {
                camera.focusMode = .continuousAutoFocus
            }
            // A cheque is held close to the camera.
            if camera.isAutoFocusRangeRestrictionSupported {
                camera.autoFocusRangeRestriction = .near
            }
        }

        /// Keeps frames in the sensor's landscape orientation, so that none is rotated.
        private static func keepSensorOrientation(_ connection: AVCaptureConnection) {
            if #available(iOS 17, *) {
                if connection.isVideoRotationAngleSupported(0) {
                    connection.videoRotationAngle = 0
                }
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .landscapeRight
            }
        }
    }

    /// Receives the camera's frames on the video queue and passes each one on as an image.
    private final class FrameForwarder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var storedDeliver: (@Sendable (CGImage) -> Void)?

        /// Where frames go; `nil` drops them. Set from the session's side and read on the video queue.
        var deliver: (@Sendable (CGImage) -> Void)? {
            get { lock.withLock { storedDeliver } }
            set { lock.withLock { storedDeliver = newValue } }
        }

        func captureOutput(
            _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
        ) {
            guard let deliver, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
                let image = FrameConversion.image(from: pixelBuffer)
            else { return }
            deliver(image)
        }
    }
#endif
