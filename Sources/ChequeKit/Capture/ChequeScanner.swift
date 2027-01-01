#if os(iOS)
    import AVFoundation
    import CoreGraphics
    import Foundation

    /// Scans a cheque with the back camera, without any interface of its own.
    ///
    /// The host app asks for access to the camera, shows ``session`` in a preview and starts a scan:
    ///
    /// ```swift
    /// guard await AVCaptureDevice.requestAccess(for: .video) else { return }
    /// let scanner = try ChequeScanner()
    /// previewLayer.session = scanner.session
    /// let front = try await scanner.scanFront { @MainActor issues in
    ///     showGuidance(for: issues)
    /// }
    /// // Ask the user to turn the cheque over.
    /// let back = try await scanner.scanBack(after: front) { @MainActor issues in
    ///     showGuidance(for: issues)
    /// }
    /// ```
    ///
    /// Frames and photos stay in memory. The cheque reads upright when the phone is held sideways with its top to the
    /// left.
    @_spi(Experimental) public final class ChequeScanner: Sendable {
        /// The reason a scanner could not be created.
        public enum SetupError: Error, Hashable {
            /// The device has no back camera, as on the simulator.
            case cameraUnavailable
            /// The back camera's frames are too small to read, as on a device that does not record 4K video.
            case unsupported
            /// The user has not given access to the camera: the host app has not asked yet, the user refused, or the
            /// device does not allow it.
            case accessNotGranted
            /// The camera could not be configured.
            case configurationFailed
        }

        /// The reason a scan ended without a result.
        public enum ScanError: Error, Hashable {
            /// Another scan of this scanner has not ended yet.
            case alreadyScanning
            /// The camera stopped with an error. A new scan starts it again.
            case cameraFailed
            /// Several photos in a row failed, had a quality issue or, on the front, did not give the reading the camera's
            /// frames agreed on.
            case photosRejected
        }

        /// The front of a scanned cheque.
        public struct FrontScan: Sendable {
            /// The cheque alone, cropped from the photo to its edges, upright and with its perspective corrected.
            public let image: CGImage
            /// The CMC-7 reading, always verified.
            public let reading: CMC7Reading
        }

        /// The back of a scanned cheque.
        public struct BackScan: Sendable {
            /// The cheque alone, cropped from the photo to its edges and with its perspective corrected.
            ///
            /// It can be upside down: nothing on a back tells which way up it is.
            public let image: CGImage
        }

        /// Whether the device can scan: it has a back camera whose frames are large enough to read.
        ///
        /// It needs no access to the camera, so the host app can check it before asking for it.
        public static var isSupported: Bool {
            CameraFrameSource.camera.map(CaptureSupport.isSupported) ?? false
        }

        // AVFoundation does not mark the session as sendable. The scanner only hands it over: the camera's own queue is
        // what starts and stops it.
        /// The capture session, for a preview of what the camera sees. The scanner starts and stops it.
        nonisolated(unsafe) public let session: AVCaptureSession

        private let source: any PhotoSource
        private let scanner: FrontScanner
        private let backScanner: BackScanner
        private let activity = ScanActivity()

        /// Sets up the back camera, without starting it.
        ///
        /// The host app must have access to the camera already: the scanner never asks for it.
        ///
        /// - Throws: ``SetupError``.
        public convenience init() throws {
            let camera = try CameraFrameSource()
            self.init(source: camera, session: camera.session, scanner: FrontScanner())
        }

        /// Creates a scanner over any source, so that tests can stand in for the camera.
        init(
            source: any PhotoSource, session: AVCaptureSession, scanner: FrontScanner,
            backScanner: BackScanner = BackScanner()
        ) {
            self.source = source
            self.session = session
            self.scanner = scanner
            self.backScanner = backScanner
        }

        /// Starts the camera and scans the front of a cheque, then stops the camera.
        ///
        /// The scan reads the camera's frames until two in a row give the same verified reading, then takes a photo and
        /// returns it only when it gives that reading too. The camera plays its shutter sound for each photo.
        ///
        /// While the camera is interrupted, as by a phone call or the app going to the background, the scan waits; it
        /// goes on by itself afterwards, with two new frames to agree. There is no time limit: cancel the task to end the
        /// scan. A cancelled scan ends once the frame or photo in progress is done, and only then can another start.
        ///
        /// The scan also waits while the cheque is cut off, too far, too dark, too bright or blurred, even if its line
        /// could be read, so that the rest of the image can be read too. Tell the user what to change through `report`.
        ///
        /// - Parameter report: Receives the quality issues of what the camera sees each time they change, starting from
        ///   none; an empty set means that they are gone. The scan waits for it, so it should return soon.
        /// - Returns: The cheque's image and its verified reading.
        /// - Throws: ``ScanError``, or `CancellationError` when the task is cancelled.
        public func scanFront(
            reportingIssues report: @escaping @Sendable (Set<QualityIssue>) async -> Void = { _ in }
        ) async throws -> FrontScan {
            let cheque = try await alone { try await scanner.scan(from: source, reportingIssues: report) }
            return FrontScan(image: cheque.image, reading: cheque.reading)
        }

        /// Starts the camera and scans the back of a cheque, then stops the camera.
        ///
        /// The scan waits until the cheque is turned over, whole, close, lit, sharp and still for about half a second,
        /// then takes a photo and returns it only when it shows no quality issue either. The camera plays its shutter
        /// sound for each photo. When the scan fails, it can be repeated with the same `front`.
        ///
        /// A back with nothing printed or written on it looks the same as a blurred one, so it is never accepted.
        ///
        /// Nothing on the back tells whose it is: the scan checks that it does not look like the front, but cannot tell
        /// the back of another cheque.
        ///
        /// Interruptions, cancellation and the lack of a time limit are as in ``scanFront(reportingIssues:)``.
        ///
        /// - Parameters:
        ///   - front: The front of the same cheque.
        ///   - report: Receives the quality issues of what the camera sees each time they change, starting from none; an
        ///     empty set means that they are gone. The scan waits for it, so it should return soon.
        /// - Returns: The image of the back.
        /// - Throws: ``ScanError``, or `CancellationError` when the task is cancelled.
        public func scanBack(
            after front: FrontScan,
            reportingIssues report: @escaping @Sendable (Set<QualityIssue>) async -> Void = { _ in }
        ) async throws -> BackScan {
            BackScan(
                image: try await alone {
                    try await backScanner.scan(from: source, after: front.image, reportingIssues: report)
                })
        }

        /// Runs a scan unless another is in progress, and turns its errors into ``ScanError``.
        private func alone<Outcome: Sendable>(_ scan: @Sendable () async throws -> Outcome) async throws -> Outcome {
            guard activity.begin() else { throw ScanError.alreadyScanning }
            defer { activity.end() }
            do {
                return try await scan()
            } catch let error as PhotoScan.ScanError {
                switch error {
                case .sourceFailed: throw ScanError.cameraFailed
                case .photosRejected: throw ScanError.photosRejected
                }
            }
        }
    }

    /// Lets one scan run at a time, as they would share the camera.
    private final class ScanActivity: @unchecked Sendable {
        private let lock = NSLock()
        private var isScanning = false

        /// Marks a scan as started, unless one is in progress.
        ///
        /// - Returns: Whether the scan may start.
        func begin() -> Bool {
            lock.withLock {
                guard !isScanning else { return false }
                isScanning = true
                return true
            }
        }

        func end() {
            lock.withLock { isScanning = false }
        }
    }
#endif
