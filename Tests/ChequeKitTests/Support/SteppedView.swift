import CoreGraphics

@testable import ChequeKit

/// Shows a cheque that is whole, close and lit in every image, except in those as wide as ``darkWidth``, where it is too
/// dark, or ``softWidth``. It signals each look, so that a test can send a frame that is not read and wait until it was looked at.
struct SteppedView: Sendable {
    /// The width of an image that shows a dark cheque.
    static let darkWidth = 66

    /// The width of an image sharp enough for a frame of the front, but not for a photo.
    static let softWidth = 67

    private let looks: AsyncStream<Int>
    private let continuation: AsyncStream<Int>.Continuation

    init() {
        (looks, continuation) = AsyncStream.makeStream(of: Int.self)
    }

    /// The cheque in a frame or photo.
    func view(_ frame: SourceFrame) -> ChequeView? {
        continuation.yield(frame.image.width)
        if frame.image.width == Self.darkWidth {
            return .make(brightness: 40, time: frame.time)
        }
        return .make(edgeWidth: frame.image.width == Self.softWidth ? 5 : 3, time: frame.time)
    }

    /// Waits until a dark image has been looked at.
    func waitUntilDarkSeen() async {
        var iterator = looks.makeAsyncIterator()
        while let width = await iterator.next(), width != Self.darkWidth {}
    }

    /// Waits until one more image, of any kind, has been looked at.
    func waitUntilSeen() async {
        var iterator = looks.makeAsyncIterator()
        _ = await iterator.next()
    }
}
