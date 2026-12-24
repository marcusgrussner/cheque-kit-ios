import CoreGraphics
import Foundation

/// One frame of a source, with what the engine needs to know about when it was taken.
struct SourceFrame: Sendable {
    let image: CGImage
    /// How many times the source had been interrupted when it took the frame. Two frames with different counts were not
    /// taken in a row. The count travels with the frame because only the latest frame is kept: an interruption reported
    /// on its own could be dropped.
    let interruptions: Int
    /// When the source took the frame, in seconds of its own clock.
    let time: TimeInterval
}

/// A source of frames for the capture engine, such as the camera.
///
/// The engine takes its frames through this protocol, as ADR-0005 requires, so its logic is tested with synthetic
/// frames: the simulator has no camera.
protocol FrameSource: Sendable {
    /// Starts delivering frames.
    ///
    /// - Parameters:
    ///   - deliver: Receives each frame, from any thread.
    ///   - fail: Receives the error that ended the frames for good, from any thread. An interruption that the source
    ///     recovers from by itself is not a failure: the frames only pause.
    func start(
        delivering deliver: @escaping @Sendable (SourceFrame) -> Void,
        failing fail: @escaping @Sendable (any Error) -> Void
    )

    /// Stops delivering frames.
    func stop()
}

/// Reads frames until two consecutive ones agree on a verified reading, as ADR-0005 requires.
///
/// The reader reads one frame at a time. A frame that cannot be read counts as a frame without a line and starts the
/// agreement over, and so does an interruption between two frames, during which the cheque may have been swapped.
struct FrameReader: Sendable {
    /// Reads one frame.
    let read: @Sendable (CGImage) async throws -> CMC7Reading
    /// Whether a frame is good enough to read. One that is not starts the agreement over.
    var isWorthReading: @Sendable (SourceFrame) async -> Bool = { _ in true }

    /// Reads frames until two consecutive ones agree, leaving their source running.
    ///
    /// - Parameter frames: The frames, which must keep only the latest one so that none is queued.
    /// - Returns: The agreed reading, or `nil` when the task is cancelled or the frames end first.
    /// - Throws: The error that ended the frames.
    func agreedReading(in frames: AsyncThrowingStream<SourceFrame, any Error>) async throws -> CMC7Reading? {
        var agreement = FrameAgreement()
        var interruptions: Int?
        for try await frame in frames {
            if frame.interruptions != interruptions {
                agreement = FrameAgreement()
                interruptions = frame.interruptions
            }
            guard await isWorthReading(frame) else {
                agreement = FrameAgreement()
                continue
            }
            let reading = try? await read(frame.image)
            // A read does not stop when the task is cancelled, so it can finish after the scan was cancelled.
            guard !Task.isCancelled else { return nil }
            if let accepted = agreement.record(reading) {
                return accepted
            }
        }
        return nil
    }
}
