import CoreGraphics
import Foundation

@testable import ChequeKit

/// A stand-in for reading a frame that stays busy until the test finishes it, so a test can send frames while a read is
/// in progress.
///
/// Frames are told apart by their width: ``frame(_:)`` makes frame `n` one pixel tall and `n` pixels wide.
final class SteppedFrameReading: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: CheckedContinuation<CMC7Reading, any Error>?
    private let startsContinuation: AsyncStream<Int>.Continuation

    /// The number of each frame as the reader starts reading it.
    let startedFrames: AsyncStream<Int>

    init() {
        (startedFrames, startsContinuation) = AsyncStream.makeStream(of: Int.self)
    }

    /// Frame `number`, told apart from the others by its width.
    static func frame(_ number: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: number, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        return context.makeImage()!
    }

    /// Reads a frame: reports that it started and waits until the test finishes it.
    func read(_ frame: CGImage) async throws -> CMC7Reading {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLock { pending = continuation }
            startsContinuation.yield(frame.width)
        }
    }

    /// Ends the read in progress with a reading or an error.
    func finish(with result: Result<CMC7Reading, any Error>) {
        let continuation = lock.withLock {
            defer { pending = nil }
            return pending
        }
        continuation?.resume(with: result)
    }
}
