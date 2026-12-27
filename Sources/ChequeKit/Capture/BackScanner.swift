import CoreGraphics
import Foundation

/// Scans the back of a cheque: waits until the cheque was turned over and shows no quality issue for a moment, then takes
/// a photo and checks it too.
///
/// The back has no CMC-7 line to agree on (ADR-0005), so nothing ties it to the front: the back of another cheque would
/// be accepted. What is checked is that it does not look like the front, which is what the camera still sees when the
/// scan starts. Nothing tells which way up a back is either.
struct BackScanner: Sendable {
    /// How long the frames must show no issue before the photo, in seconds. The hand that turned the cheque over needs a
    /// moment to leave the frame, and the camera to focus.
    static let stillTime: TimeInterval = 0.5

    private let view: @Sendable (SourceFrame, SideSignature) throws -> ChequeView?
    private let crop: @Sendable (CGImage) throws -> CGImage?

    /// Creates a scanner.
    ///
    /// - Parameters:
    ///   - view: Finds the cheque in a frame and compares it with the front.
    ///   - crop: Crops a photo to the cheque and straightens it.
    init(
        view: @escaping @Sendable (SourceFrame, SideSignature) throws -> ChequeView? = {
            try ChequeView(in: $0, comparedWithFront: $1)
        },
        crop: @escaping @Sendable (CGImage) throws -> CGImage? = { photo in
            try ChequeDetector.corners(in: photo).map { try PerspectiveCorrector.corrected(photo, corners: $0) }
        }
    ) {
        self.view = view
        self.crop = crop
    }

    /// Starts the source, scans the back of a cheque, then stops the source.
    ///
    /// - Parameters:
    ///   - source: The source of frames and photos.
    ///   - front: The front of the cheque, cropped and straightened.
    ///   - report: Receives the quality issues of the frames each time they change, starting from none.
    /// - Returns: The back of the cheque, cropped from the photo and straightened.
    /// - Throws: ``PhotoScan/ScanError``, or `CancellationError` when the task is cancelled.
    func scan(
        from source: some PhotoSource, after front: CGImage,
        reportingIssues report: @escaping @Sendable (Set<QualityIssue>) async -> Void = { _ in }
    ) async throws -> CGImage {
        let signature = SideSignature(front)
        let view: @Sendable (SourceFrame) throws -> ChequeView? = { [view] in try view($0, signature) }
        let monitor = QualityMonitor(view: view, report: report)
        return try await PhotoScan.run(
            from: source, ready: { try await Self.waitUntilStill($0, monitor: monitor) },
            accept: { photo, _ in
                guard ChequeView.hasNoIssues(inPhoto: photo, view: view) else { return nil }
                return (try? crop(photo)) ?? nil
            })
    }

    /// Goes through the frames until they have shown no issue for ``stillTime``, without an interruption.
    ///
    /// - Returns: Nothing to match the photo with, or `nil` when the task is cancelled or the frames end first.
    private static func waitUntilStill(
        _ frames: AsyncThrowingStream<SourceFrame, any Error>, monitor: QualityMonitor
    ) async throws -> Void? {
        var start: SourceFrame?
        for try await frame in frames {
            let isGood = await monitor.check(frame)
            guard !Task.isCancelled else { return nil }
            guard isGood else {
                start = nil
                continue
            }
            guard let first = start, first.interruptions == frame.interruptions else {
                start = frame
                continue
            }
            if frame.time - first.time >= stillTime { return () }
        }
        return nil
    }
}

extension ChequeView {
    /// Finds the cheque in a frame and tells whether it still shows its front.
    init?(in frame: SourceFrame, comparedWithFront front: SideSignature) throws {
        guard let view = try ChequeView(in: frame) else { return nil }
        self = view
        showsFront = front.matches(
            SideSignature(try PerspectiveCorrector.corrected(frame.image, corners: view.corners)))
    }
}
