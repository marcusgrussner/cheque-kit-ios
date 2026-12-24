import CoreGraphics

@testable import ChequeKit

/// Shows a cheque that is whole, close and lit in every image, except in those as wide as ``darkWidth``, where it is too
/// dark. It signals each look, so that a test can send a frame that is not read and wait until it was looked at.
struct SteppedView: Sendable {
    /// The width of an image that shows a dark cheque.
    static let darkWidth = 66

    private let looks: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() {
        (looks, continuation) = AsyncStream.makeStream(of: Void.self)
    }

    /// The cheque in a frame or photo.
    func view(_ frame: SourceFrame) -> ChequeView? {
        if frame.image.width == Self.darkWidth {
            continuation.yield()
            return .make(brightness: 40, time: frame.time)
        }
        return .make(time: frame.time)
    }

    /// Waits until a dark image has been looked at.
    func waitUntilDarkSeen() async {
        var iterator = looks.makeAsyncIterator()
        await iterator.next()
    }
}
