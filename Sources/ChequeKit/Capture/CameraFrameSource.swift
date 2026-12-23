#if os(iOS)
    import AVFoundation
    import CoreGraphics
    import Foundation

    /// Delivers the back camera's frames, at the smallest size the reader can read, and takes photos between them, as
    /// ADR-0005 requires.
    ///
    /// The photo is as large as the format of the frames allows, from the size of a frame upwards (ADR-0007).
    ///
    /// Frames and photos come in the camera sensor's own landscape orientation, so none is rotated: the cheque reads upright
    /// when the phone is held sideways with its top to the left. A frame the reader has no time for is dropped by the
    /// camera itself. Asking for camera permission is the host app's: without it, no frame arrives.
    @_spi(Experimental) public final class CameraFrameSource: PhotoSource, @unchecked Sendable {
        /// The reason the camera could not be set up.
        public enum SetupError: Error, Hashable {
            /// The device has no back camera.
            case cameraUnavailable
            /// The back camera has no format whose frames are large enough to read.
            case unsupported
            /// The camera could not be configured.
            case configurationFailed
        }

        /// The reason a photo could not be taken, when the camera gives none of its own.
        public enum PhotoError: Error, Hashable {
            /// The camera is not running, or was interrupted.
            case cameraNotRunning
            /// The camera delivered no image.
            case noImage
        }

        /// The capture session, for a preview of what the camera sees.
        public let session = AVCaptureSession()

        private let sessionQueue = DispatchQueue(label: "ChequeKit.CameraFrameSource.session")
        private let photoOutput = AVCapturePhotoOutput()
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
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: Self.pixelFormat]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(forwarder, queue: DispatchQueue(label: "ChequeKit.CameraFrameSource.video"))

            session.beginConfiguration()
            defer { session.commitConfiguration() }
            session.sessionPreset = .inputPriority
            guard session.canAddInput(input), session.canAddOutput(output) else { throw .configurationFailed }
            session.addInput(input)
            session.addOutput(output)
            guard session.canAddOutput(photoOutput) else { throw .configurationFailed }
            session.addOutput(photoOutput)
            do {
                try Self.configure(camera, format: format)
            } catch {
                throw .configurationFailed
            }
            guard photoOutput.availablePhotoPixelFormatTypes.contains(Self.pixelFormat) else {
                throw .configurationFailed
            }
            // Set after the format, whose photo sizes it must match, and before the camera starts, as changing it later
            // rebuilds the session.
            Self.allowLargestPhoto(from: photoOutput, format: format)
            for connection in [output, photoOutput].compactMap({ $0.connection(with: .video) }) {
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

        /// Takes a photo while the frames keep coming, as large as the format of the frames allows.
        ///
        /// The camera plays its shutter sound.
        ///
        /// - Throws: ``PhotoError``, or the camera's own error.
        public func takePhoto() async throws -> CGImage {
            try await withCheckedThrowingContinuation { continuation in
                sessionQueue.async {
                    // Asking for a photo without an active connection raises an exception.
                    guard self.session.isRunning, let connection = self.photoOutput.connection(with: .video),
                        connection.isActive, connection.isEnabled
                    else {
                        continuation.resume(throwing: PhotoError.cameraNotRunning)
                        return
                    }
                    self.photoOutput.capturePhoto(
                        with: Self.photoSettings(for: self.photoOutput), delegate: PhotoReceiver(continuation))
                }
            }
        }

        // MARK: - Photo

        /// Uncompressed, so that nothing is lost to JPEG before the photo is read.
        private static let pixelFormat = kCVPixelFormatType_32BGRA

        private static func allowLargestPhoto(from output: AVCapturePhotoOutput, format: AVCaptureDevice.Format) {
            if #available(iOS 16, *) {
                guard let size = CaptureSupport.photoSize(among: format.supportedMaxPhotoDimensions) else { return }
                output.maxPhotoDimensions = size
            } else {
                output.isHighResolutionCaptureEnabled = true
            }
        }

        private static func photoSettings(for output: AVCapturePhotoOutput) -> AVCapturePhotoSettings {
            let settings = AVCapturePhotoSettings(format: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat])
            // Each photo asks for the size too: on its own it would come at the format's smallest.
            if #available(iOS 16, *) {
                settings.maxPhotoDimensions = output.maxPhotoDimensions
            } else {
                settings.isHighResolutionPhotoEnabled = true
            }
            return settings
        }

        // MARK: - Configuration

        /// The camera's format at the smallest readable frame size that suits frames and a photo best.
        private static func readableFormat(of camera: AVCaptureDevice) -> AVCaptureDevice.Format? {
            let dimensions = camera.formats.map { CMVideoFormatDescriptionGetDimensions($0.formatDescription) }
            guard let size = CaptureSupport.smallestReadable(among: dimensions) else { return nil }
            let candidates = camera.formats.filter {
                let candidate = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
                return candidate.width == size.width && candidate.height == size.height
            }
            return CaptureSupport.bestFormat(among: candidates.map(traits)).map { candidates[$0] }
        }

        private static func traits(of format: AVCaptureDevice.Format) -> CaptureSupport.FormatTraits {
            let pixels = CMFormatDescriptionGetMediaSubType(format.formatDescription)
            return CaptureSupport.FormatTraits(
                isFastEnough: format.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 30 },
                isEightBit: pixels == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                    || pixels == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                photo: photoSize(of: format),
                hasHighPhotoQuality: format.isHighPhotoQualitySupported)
        }

        private static func photoSize(of format: AVCaptureDevice.Format) -> CMVideoDimensions {
            if #available(iOS 16, *) {
                return CaptureSupport.photoSize(among: format.supportedMaxPhotoDimensions)
                    ?? CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            }
            return format.highResolutionStillImageDimensions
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

        /// Keeps frames and photos in the sensor's landscape orientation, so that none is rotated.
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

    /// Receives one photo and hands it over once the camera is done with it.
    ///
    /// The camera calls it from one queue at a time, and always ends with `didFinishCaptureFor`, so the photo is handed
    /// over exactly once.
    private final class PhotoReceiver: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
        private let continuation: CheckedContinuation<CGImage, any Error>
        private var result: Result<CGImage, any Error> = .failure(CameraFrameSource.PhotoError.noImage)
        /// Keeps the receiver alive until the camera is done with it.
        private var keptAlive: PhotoReceiver?

        init(_ continuation: CheckedContinuation<CGImage, any Error>) {
            self.continuation = continuation
            super.init()
            keptAlive = self
        }

        func photoOutput(
            _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?
        ) {
            if let error {
                result = .failure(error)
            } else if let pixelBuffer = photo.pixelBuffer, let image = FrameConversion.image(from: pixelBuffer) {
                result = .success(image)
            }
        }

        func photoOutput(
            _ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
            error: (any Error)?
        ) {
            if let error {
                result = .failure(error)
            }
            continuation.resume(with: result)
            keptAlive = nil
        }
    }
#endif
