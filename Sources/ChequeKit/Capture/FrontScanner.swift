import CoreGraphics

/// A source of frames that can also take a photo while it delivers them, such as the camera.
protocol PhotoSource: FrameSource {
    /// Takes a photo, turned the same way as the frames.
    func takePhoto() async throws -> CGImage
}

/// Scans the front of a cheque: reads frames until two agree, then takes a photo and reads it too, as ADR-0005 requires.
///
/// The cheque can move, or be swapped for another, between the frames and the photo. The photo therefore counts only
/// when it gives the reading the frames agreed on, which ties the image to its reading. Any other photo is discarded
/// and the scan goes back to the frames, where two new ones must agree. A frame that arrives while the reader is busy
/// replaces the one waiting, if any, so the next frame read is always the latest.
struct FrontScanner: Sendable {
    /// The reason a scan ended without a photo.
    enum ScanError: Error, Hashable {
        /// The source of frames failed and will deliver no more.
        case sourceFailed
        /// As many photos as ``FrontScanner/photoLimit`` failed or did not give the reading the frames agreed on.
        case photosRejected
    }

    /// The number of photos a scan takes before it gives up.
    static let photoLimit = 3

    private let view: @Sendable (SourceFrame) throws -> ChequeView?
    private let read: @Sendable (CGImage) async throws -> ChequeReader.ReadCheque

    /// Creates a scanner.
    ///
    /// - Parameters:
    ///   - view: Finds the cheque in a frame, to tell its quality issues.
    ///   - read: Reads the cheque in one frame or photo. By default, a ``ChequeReader``.
    init(
        view: @escaping @Sendable (SourceFrame) throws -> ChequeView? = { try ChequeView(in: $0) },
        read: @escaping @Sendable (CGImage) async throws -> ChequeReader.ReadCheque = {
            try await ChequeReader().readCheque(in: $0)
        }
    ) {
        self.view = view
        self.read = read
    }

    /// Starts the source, scans the front of a cheque, then stops the source.
    ///
    /// The source keeps running while a photo is taken and read, so that a rejected photo costs no restart.
    ///
    /// Quality issues only guide the user: a frame that has some is read all the same, and accepted if it can be read.
    ///
    /// - Parameters:
    ///   - source: The source of frames and photos.
    ///   - report: Receives the quality issues of the frames each time they change, starting from none. Without it, no
    ///     frame is checked for them.
    /// - Returns: The cheque, cropped from the photo and straightened, and its verified reading.
    /// - Throws: ``ScanError``, or `CancellationError` when the task is cancelled, even while a photo is being taken or
    ///   read.
    func scan(
        from source: some PhotoSource, reportingIssues report: (@Sendable (Set<QualityIssue>) async -> Void)? = nil
    ) async throws -> ChequeReader.ReadCheque {
        let (frames, continuation) = AsyncThrowingStream.makeStream(
            of: SourceFrame.self, bufferingPolicy: .bufferingNewest(1))
        source.start(
            delivering: { continuation.yield($0) },
            failing: { continuation.finish(throwing: $0) })
        defer {
            source.stop()
            continuation.finish()
        }

        var frameReader = FrameReader { [read] in try await read($0).reading }
        if let report {
            let monitor = QualityMonitor(view: view, report: report)
            frameReader.willRead = { await monitor.check($0) }
        }
        for _ in 1...Self.photoLimit {
            let agreement: CMC7Reading?
            do {
                agreement = try await frameReader.agreedReading(in: frames)
            } catch {
                try Task.checkCancellation()
                throw ScanError.sourceFailed
            }
            // Without an agreed reading the frames ended with no error, which only happens when the task is cancelled.
            guard let agreed = agreement else { throw CancellationError() }
            let accepted = await cheque(from: source, matching: agreed)
            // Neither a photo nor a read stops when the task is cancelled, so either can finish after it.
            try Task.checkCancellation()
            if let accepted { return accepted }
        }
        // No frame is read after the last photo, so a source that failed during it has not been noticed yet.
        continuation.finish()
        do {
            for try await _ in frames {}
        } catch {
            throw ScanError.sourceFailed
        }
        throw ScanError.photosRejected
    }

    /// Takes a photo and reads it.
    ///
    /// - Returns: The cheque in the photo, or `nil` when the photo fails, cannot be read or gives another reading than
    ///   `agreed`.
    private func cheque(
        from source: some PhotoSource, matching agreed: CMC7Reading
    ) async -> ChequeReader.ReadCheque? {
        guard let photo = try? await source.takePhoto(), !Task.isCancelled,
            let cheque = try? await read(photo), cheque.reading == agreed
        else { return nil }
        return cheque
    }
}
