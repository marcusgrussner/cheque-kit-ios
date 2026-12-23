import CoreGraphics

/// A source of frames that can also take a photo while it delivers them, such as the camera.
@_spi(Experimental) public protocol PhotoSource: FrameSource {
    /// Takes a photo, turned the same way as the frames.
    func takePhoto() async throws -> CGImage
}

/// Scans the front of a cheque: reads frames until two agree, then takes a photo and reads it too, as ADR-0005 requires.
///
/// The cheque can move, or be swapped for another, between the frames and the photo. The photo therefore counts only
/// when it gives the reading the frames agreed on, which ties the image to its reading. Any other photo is discarded
/// and the scan goes back to the frames, where two new ones must agree.
@_spi(Experimental) public struct FrontScanner: Sendable {
    /// A photo of the front together with the verified reading that it and two frames gave.
    public struct ReadPhoto: Sendable {
        /// The photo as the camera took it.
        public let photo: CGImage
        /// The verified reading.
        public let reading: CMC7Reading
    }

    /// The reason a scan ended without a photo.
    public enum ScanError: Error, Hashable {
        /// As many photos as ``FrontScanner/photoLimit`` failed or did not give the reading the frames agreed on.
        case photosRejected
    }

    /// The number of photos a scan takes before it gives up.
    public static let photoLimit = 3

    private let read: @Sendable (CGImage) async throws -> CMC7Reading

    /// Creates a scanner.
    ///
    /// - Parameter read: Reads one frame or photo. By default, a ``ChequeReader``.
    public init(read: @escaping @Sendable (CGImage) async throws -> CMC7Reading = { try await ChequeReader().read($0) })
    {
        self.read = read
    }

    /// Starts the source, scans the front of a cheque, then stops the source.
    ///
    /// The source keeps running while a photo is taken and read, so that a rejected photo costs no restart.
    ///
    /// - Parameter source: The source of frames and photos.
    /// - Returns: The photo and its verified reading.
    /// - Throws: ``ScanError/photosRejected`` when no photo repeats the reading of the frames, or `CancellationError`
    ///   when the task is cancelled, even while a photo is being taken or read.
    public func scan(from source: some PhotoSource) async throws -> ReadPhoto {
        let (frames, continuation) = AsyncStream.makeStream(of: CGImage.self, bufferingPolicy: .bufferingNewest(1))
        source.start { continuation.yield($0) }
        defer {
            source.stop()
            continuation.finish()
        }

        let frameReader = FrameReader(read: read)
        for _ in 1...Self.photoLimit {
            // Without an agreed reading the frames have ended, which only happens when the task is cancelled.
            guard let agreed = await frameReader.agreedReading(in: frames) else { throw CancellationError() }
            let accepted = await photo(from: source, matching: agreed)
            // Neither a photo nor a read stops when the task is cancelled, so either can finish after it.
            try Task.checkCancellation()
            if let accepted { return accepted }
        }
        throw ScanError.photosRejected
    }

    /// Takes a photo and reads it.
    ///
    /// - Returns: The photo, or `nil` when it fails, cannot be read or gives another reading than `agreed`.
    private func photo(from source: some PhotoSource, matching agreed: CMC7Reading) async -> ReadPhoto? {
        guard let photo = try? await source.takePhoto(), !Task.isCancelled,
            let reading = try? await read(photo), reading == agreed
        else { return nil }
        return ReadPhoto(photo: photo, reading: reading)
    }
}
