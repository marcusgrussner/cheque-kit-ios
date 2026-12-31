import CoreGraphics
import Foundation

@testable import ChequeKit

extension ChequeView {
    /// A straight cheque, by default whole, close, lit and sharp, in the middle of a frame of 2,000 by 1,125 pixels.
    ///
    /// The height is by default a cheque's for its width, and `left`, where its left edge is, centres it by default.
    static func make(
        width: CGFloat = 1600, height: CGFloat? = nil, left: CGFloat? = nil,
        frame: CGSize = CGSize(width: 2000, height: 1125), brightness: Int = 200, edgeWidth: CGFloat? = 3,
        time: TimeInterval = 0
    ) -> ChequeView {
        let height = height ?? width / ChequeSize.aspectRatio
        let place = CGRect(
            x: left ?? (frame.width - width) / 2, y: (frame.height - height) / 2, width: width, height: height)
        return ChequeView(
            corners: ChequeCorners(
                topLeft: CGPoint(x: place.minX, y: place.maxY), topRight: CGPoint(x: place.maxX, y: place.maxY),
                bottomRight: CGPoint(x: place.maxX, y: place.minY), bottomLeft: CGPoint(x: place.minX, y: place.minY)),
            frameSize: frame, brightness: brightness, time: time, edgeWidth: edgeWidth)
    }
}
