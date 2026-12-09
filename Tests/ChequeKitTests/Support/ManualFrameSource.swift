import CoreGraphics
import Foundation

@_spi(Experimental) @testable import ChequeKit

/// A frame source the test drives by hand: it delivers a frame only when the test sends one.
final class ManualFrameSource: FrameSource, @unchecked Sendable {
    private let lock = NSLock()
    private var deliver: (@Sendable (CGImage) -> Void)?
    private var stopped = false
    private let starts: AsyncStream<Void>
    private let startsContinuation: AsyncStream<Void>.Continuation

    init() {
        (starts, startsContinuation) = AsyncStream.makeStream(of: Void.self)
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
}
