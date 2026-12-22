import SwiftUI

/// An outline over the camera preview, in the shape of a cheque, to fit the cheque in.
///
/// The reader finds the cheque by its four edges, so the outline leaves background on every side: filling the frame's
/// length would cut off the ends of the cheque. At 80% of the frame's length, the cheque is still about 3,070 pixels
/// long in a 4K frame.
struct ChequeOutline: View {
    /// A cheque is 175 mm by 75 mm.
    private static let chequeAspectRatio: CGFloat = 175 / 75

    /// The camera's 4K frames are 16:9. The preview shows them whole, with their long side along the screen's.
    private static let frameAspectRatio: CGFloat = 16 / 9

    /// The share of the frame's length the outline covers.
    private static let lengthShare: CGFloat = 0.8

    var body: some View {
        GeometryReader { proxy in
            let size = Self.outlineSize(in: proxy.size)
            RoundedRectangle(cornerRadius: 6)
                .stroke(.white, style: StrokeStyle(lineWidth: 3, dash: [12, 8]))
                .frame(width: size.width, height: size.height)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The size of the outline over a preview that fills `container`.
    private static func outlineSize(in container: CGSize) -> CGSize {
        let longSide = max(container.width, container.height)
        let shortSide = min(container.width, container.height)
        let frameLength = min(longSide, shortSide * frameAspectRatio)
        let length = frameLength * lengthShare
        let height = length / chequeAspectRatio
        return container.width >= container.height
            ? CGSize(width: length, height: height) : CGSize(width: height, height: length)
    }
}
