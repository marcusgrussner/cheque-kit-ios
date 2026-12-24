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
    /// camera itself.
    ///
    /// The session restarts by itself after an interruption, such as a phone call or the app going to the background, so
    /// the frames only pause. An error of the session ends them.
    final class CameraFrameSource: PhotoSource, @unchecked Sendable {
        /// The reason a photo could not be taken, when the camera gives none of its own.
        enum PhotoError: Error, Hashable {
            /// The camera is not running, or was interrupted.
            case cameraNotRunning
            /// The camera delivered no image.
            case noImage
        }

        /// The capture session, for a preview of what the camera sees.
        let session = AVCaptureSession()

        private let sessionQueue = DispatchQueue(label: "ChequeKit.CameraFrameSource.session")
        private let photoOutput = AVCapturePhotoOutput()
        private let forwarder = FrameForwarder()
        private let observers: [any NSObjectProtocol]

        /// The back camera frames and photos come from, or `nil` when the device has none.
        static var camera: AVCaptureDevice? {
            .default(.builtInWideAngleCamera, for: .video, position: .back)
        }

        /// Sets up the back camera at the smallest frame size the reader can read.
        ///
        /// It never asks for access to the camera: using the camera before the host app has asked would show the system's
        /// dialog.
        init() throws(ChequeScanner.SetupError) {
            observers = Self.observe(session, reportingTo: forwarder)
            guard let camera = Self.camera else { throw .cameraUnavailable }
            guard let format = Self.readableFormat(of: camera) else { throw .unsupported }
            guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { throw .accessNotGranted }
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

        deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        /// Starts the camera and delivers each frame through `deliver`, on the camera's video queue.
        ///
        /// The camera starts on a queue of its own, as starting it blocks, so this returns at once.
        func start(
            delivering deliver: @escaping @Sendable (SourceFrame) -> Void,
            failing fail: @escaping @Sendable (any Error) -> Void
        ) {
            forwarder.receiver = FrameForwarder.Receiver(deliver: deliver, fail: fail)
            sessionQueue.async { self.session.startRunning() }
        }

        /// Stops delivering frames and stops the camera.
        func stop() {
            forwarder.receiver = nil
            sessionQueue.async { self.session.stopRunning() }
        }

        /// Takes a photo while the frames keep coming, as large as the format of the frames allows.
        ///
        /// The camera plays its shutter sound.
        ///
        /// - Throws: ``PhotoError``, or the camera's own error.
        func takePhoto() async throws -> CGImage {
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

        // MARK: - Interruptions and Errors

        /// Reports the session's interruptions and errors to `forwarder`.
        ///
        /// - Returns: The observers, to remove when the session is done with.
        private static func observe(
            _ session: AVCaptureSession, reportingTo forwarder: FrameForwarder
        ) -> [any NSObjectProtocol] {
            [
                NotificationCenter.default.addObserver(
                    forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil
                ) { _ in forwarder.countInterruption() },
                NotificationCenter.default.addObserver(
                    forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
                ) { notification in
                    forwarder.receiver?.fail(
                        notification.userInfo?[AVCaptureSessionErrorKey] as? any Error ?? AVError(.unknown))
                },
            ]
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
        /// Where frames and the error that ends them go.
        struct Receiver {
            let deliver: @Sendable (SourceFrame) -> Void
            let fail: @Sendable (any Error) -> Void
        }

        private let lock = NSLock()
        private var storedReceiver: Receiver?
        private var interruptions = 0

        /// Where frames go; `nil` drops them. Set from the session's side and read on the video queue.
        var receiver: Receiver? {
            get { lock.withLock { storedReceiver } }
            set { lock.withLock { storedReceiver = newValue } }
        }

        /// Marks the frames from now on as taken after one more interruption.
        func countInterruption() {
            lock.withLock { interruptions += 1 }
        }

        func captureOutput(
            _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
        ) {
            guard let receiver, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
                let image = FrameConversion.image(from: pixelBuffer)
            else { return }
            receiver.deliver(
                SourceFrame(
                    image: image, interruptions: lock.withLock { interruptions },
                    time: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds))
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
