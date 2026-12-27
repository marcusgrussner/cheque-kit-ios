import CoreGraphics

/// A source of frames that can also take a photo while it delivers them, such as the camera.
protocol PhotoSource: FrameSource {
    /// Takes a photo, turned the same way as the frames.
    func takePhoto() async throws -> CGImage
}

/// The course a scan of either side takes: it waits for its frames to be ready, then takes a photo, and goes back to the
/// frames when the photo is rejected.
///
/// A frame that arrives while the last one is being looked at replaces the one waiting, if any, so the next frame is
/// always the latest.
enum PhotoScan {
    /// The reason a scan ended without a photo.
    enum ScanError: Error, Hashable {
        /// The source of frames failed and will deliver no more.
        case sourceFailed
        /// As many photos as ``PhotoScan/photoLimit`` failed or were rejected.
        case photosRejected
    }

    /// The number of photos a scan takes before it gives up.
    static let photoLimit = 3

    /// Starts the source, scans one side of a cheque, then stops the source.
    ///
    /// The source keeps running while a photo is taken and looked at, so that a rejected photo costs no restart.
    ///
    /// - Parameters:
    ///   - source: The source of frames and photos.
    ///   - ready: Goes through the frames until it is time for a photo, and returns what the photo must match. It
    ///     returns `nil` when the task is cancelled or the frames end first.
    ///   - accept: Returns the outcome of a photo, or `nil` to reject it.
    /// - Returns: The outcome of the first photo accepted.
    /// - Throws: ``ScanError``, or `CancellationError` when the task is cancelled, even while a photo is being taken or
    ///   looked at.
    static func run<Expectation: Sendable, Outcome: Sendable>(
        from source: some PhotoSource,
        ready: @Sendable (AsyncThrowingStream<SourceFrame, any Error>) async throws -> Expectation?,
        accept: @Sendable (CGImage, Expectation) async -> Outcome?
    ) async throws -> Outcome {
        let (frames, continuation) = AsyncThrowingStream.makeStream(
            of: SourceFrame.self, bufferingPolicy: .bufferingNewest(1))
        source.start(
            delivering: { continuation.yield($0) },
            failing: { continuation.finish(throwing: $0) })
        defer {
            source.stop()
            continuation.finish()
        }

        for _ in 1...photoLimit {
            let expectation: Expectation?
            do {
                expectation = try await ready(frames)
            } catch {
                try Task.checkCancellation()
                throw ScanError.sourceFailed
            }
            // Frames that end with no error before they are ready only do so when the task is cancelled.
            guard let expectation else { throw CancellationError() }
            let photo = try? await source.takePhoto()
            // Neither a photo nor a look at it stops when the task is cancelled, so either can finish after it.
            try Task.checkCancellation()
            let outcome = if let photo { await accept(photo, expectation) } else { Outcome?.none }
            try Task.checkCancellation()
            if let outcome { return outcome }
        }
        // No frame is looked at after the last photo, so a source that failed during it has not been noticed yet.
        continuation.finish()
        do {
            for try await _ in frames {}
        } catch {
            throw ScanError.sourceFailed
        }
        throw ScanError.photosRejected
    }
}
