import CoreGraphics

/// Scans the front of a cheque: reads frames until two agree, then takes a photo and reads it too, as ADR-0005 requires.
///
/// The cheque can move, or be swapped for another, between the frames and the photo. The photo therefore counts only
/// when it gives the reading the frames agreed on, which ties the image to its reading. Any other photo is discarded
/// and the scan goes back to the frames, where two new ones must agree.
///
/// A frame or photo with a quality issue that holds the scan back is not read at all: its line might be readable, but
/// the host app also needs an image in which a person can read the rest.
struct FrontScanner: Sendable {
    /// The issues that guide the user without holding the scan back. Movement matters only when it smears the frame, and
    /// a smeared frame is blurred, which does hold the scan back.
    static let guidingOnly: Set<QualityIssue> = [.moving]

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
    /// - Parameters:
    ///   - source: The source of frames and photos.
    ///   - report: Receives the quality issues of the frames each time they change, starting from none.
    /// - Returns: The cheque, cropped from the photo and straightened, and its verified reading.
    /// - Throws: ``PhotoScan/ScanError``, or `CancellationError` when the task is cancelled.
    func scan(
        from source: some PhotoSource,
        reportingIssues report: @escaping @Sendable (Set<QualityIssue>) async -> Void = { _ in }
    ) async throws -> ChequeReader.ReadCheque {
        let monitor = QualityMonitor(
            guidingOnly: Self.guidingOnly, edgeWidth: EdgeWidth.Limits.front.frame, view: view, report: report)
        let frameReader = FrameReader(
            read: { [read] in try await read($0).reading }, isWorthReading: { await monitor.check($0) })
        return try await PhotoScan.run(
            from: source, ready: { try await frameReader.agreedReading(in: $0) },
            accept: { await cheque(in: $0, matching: $1) })
    }

    /// Reads a photo.
    ///
    /// - Returns: The cheque in the photo, or `nil` when the photo has a quality issue, cannot be read or gives another
    ///   reading than `agreed`.
    private func cheque(in photo: CGImage, matching agreed: CMC7Reading) async -> ChequeReader.ReadCheque? {
        // The light can change after the frames agreed, and the cheque can move.
        guard ChequeView.hasNoIssues(inPhoto: photo, edgeWidth: EdgeWidth.Limits.front.photo, view: view),
            let cheque = try? await read(photo),
            cheque.reading == agreed
        else { return nil }
        return cheque
    }
}
