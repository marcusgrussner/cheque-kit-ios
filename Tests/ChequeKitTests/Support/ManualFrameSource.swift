import CoreGraphics
import Foundation

@_spi(Experimental) @testable import ChequeKit

/// A camera the test drives by hand: it delivers a frame only when the test sends one, and a photo it was asked for only
/// when the test finishes it.
final class ManualFrameSource: PhotoSource, @unchecked Sendable {
    private let lock = NSLock()
    private var deliver: (@Sendable (CGImage) -> Void)?
    private var stopped = false
    private let starts: AsyncStream<Void>
    private let startsContinuation: AsyncStream<Void>.Continuation
    private var pendingPhoto: CheckedContinuation<CGImage, any Error>?
    private let photoRequests: AsyncStream<Void>
    private let photoRequestsContinuation: AsyncStream<Void>.Continuation

    init() {
        (starts, startsContinuation) = AsyncStream.makeStream(of: Void.self)
        (photoRequests, photoRequestsContinuation) = AsyncStream.makeStream(of: Void.self)
    }

    /// Whether the reader has stopped the source.
    var isStopped: Bool {
        lock.withLock { stopped }
    }

    func start(delivering deliver: @escaping @Sendable (CGImage) -> Void) {
        lock.withLock { self.deliver = deliver }
        startsContinuation.yield()
    }

    func stop() {
        lock.withLock { stopped = true }
    }

    /// Waits until the reader has started the source, so that frames sent afterwards reach it.
    func waitUntilStarted() async {
        var iterator = starts.makeAsyncIterator()
        _ = await iterator.next()
    }

    /// Delivers a frame, as a camera would when it captures one.
    func send(_ frame: CGImage) {
        let deliver = lock.withLock { self.deliver }
        deliver?(frame)
    }

    func takePhoto() async throws -> CGImage {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLock { pendingPhoto = continuation }
            photoRequestsContinuation.yield()
        }
    }

    /// Waits until a photo is asked for, so that finishing it afterwards reaches the request.
    func waitUntilPhotoRequested() async {
        var iterator = photoRequests.makeAsyncIterator()
        _ = await iterator.next()
    }

    /// Ends the photo in progress with an image or an error.
    func finishPhoto(with result: Result<CGImage, any Error>) {
        let continuation = lock.withLock {
            defer { pendingPhoto = nil }
            return pendingPhoto
        }
        continuation?.resume(with: result)
    }
}
