import CoreGraphics

/// A source of frames for the capture engine, such as the camera.
///
/// The engine takes its frames through this protocol, as ADR-0005 requires, so its logic is tested with synthetic
/// frames: the simulator has no camera.
@_spi(Experimental) public protocol FrameSource: Sendable {
    /// Starts delivering frames, each through `deliver`, from any thread.
    func start(delivering deliver: @escaping @Sendable (CGImage) -> Void)

    /// Stops delivering frames.
    func stop()
}

/// Reads the frames of a source until two consecutive frames agree on a verified reading, as ADR-0005 requires.
///
/// The reader reads one frame at a time. A frame that arrives while it is busy replaces the one waiting, if any, so
/// frames are never queued and the next frame read is always the latest. A frame that cannot be read counts as a frame
/// without a line and starts the agreement over.
@_spi(Experimental) public struct FrameReader: Sendable {
    private let read: @Sendable (CGImage) async throws -> CMC7Reading

    /// Creates a reader of frames.
    ///
    /// - Parameter read: Reads one frame. By default, a ``ChequeReader``.
    public init(read: @escaping @Sendable (CGImage) async throws -> CMC7Reading = { try await ChequeReader().read($0) })
    {
        self.read = read
    }

    /// Starts the source and reads its frames until two consecutive ones agree, then stops it.
    ///
    /// - Parameter source: The source of frames.
    /// - Returns: The agreed reading, or `nil` when the task is cancelled first, even while a frame is being read.
    public func agreedReading(from source: some FrameSource) async -> CMC7Reading? {
        let (frames, continuation) = AsyncStream.makeStream(of: CGImage.self, bufferingPolicy: .bufferingNewest(1))
        source.start { continuation.yield($0) }
        defer {
            source.stop()
            continuation.finish()
        }

        return await agreedReading(in: frames)
    }

    /// Reads frames until two consecutive ones agree, leaving their source running.
    ///
    /// - Parameter frames: The frames, which must keep only the latest one so that none is queued.
    /// - Returns: The agreed reading, or `nil` when the task is cancelled or the frames end first.
    func agreedReading(in frames: AsyncStream<CGImage>) async -> CMC7Reading? {
        var agreement = FrameAgreement()
        for await frame in frames {
            let reading = try? await read(frame)
            // A read does not stop when the task is cancelled, so it can finish after the scan was cancelled.
            guard !Task.isCancelled else { return nil }
            if let accepted = agreement.record(reading) {
                return accepted
            }
        }
        return nil
    }
}
