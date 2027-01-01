import CoreGraphics

/// How wide the edges of the print and the writing on a cheque are, to tell whether its image is blurred.
///
/// A sharp edge goes from paper to ink in a few pixels, and blur spreads it over more. Unlike the amount of fine detail,
/// this does not depend on how much is printed, which differs a lot between the front and the back (ADR-0009).
enum EdgeWidth {
    /// The widest the edges may be in an image that a person can read without effort, in pixels of a cheque 2,400
    /// pixels wide.
    ///
    /// The print of the front is finer than what is on the back, so less blur makes it hard to read. A photo is sharper
    /// than a frame taken with the same focus.
    struct Limits: Sendable {
        let frame: CGFloat
        let photo: CGFloat

        static let front = Limits(frame: 5.1, photo: 4.6)
        static let back = Limits(frame: 6.4, photo: 6.2)
    }

    /// The width every cheque is resized to, so that the widths compare.
    private static let chequeWidth = 2400
    /// How much darker than the paper beside it something must be to count, from 0 to 255: noise and the pattern of the
    /// paper stay below it.
    private static let smallestContrast: Float = 35
    /// The fewest edges that say anything. Sharp images of real cheques had 400 or more in each direction.
    private static let fewestEdges = 20

    /// Measures the edges of a cheque.
    ///
    /// - Parameter cheque: An image cropped to the cheque and straightened.
    /// - Returns: The median width of the edges along or across the cheque, whichever is wider, as movement blurs one
    ///   direction only. It is infinite when there are hardly any edges: a cheque that is badly blurred shows none, and
    ///   cannot be told from a blank one.
    static func measure(in cheque: CGImage) -> CGFloat {
        let width = chequeWidth
        let height = Int((CGFloat(width) / ChequeSize.aspectRatio).rounded())
        let pixels = GreyImage(cheque, width: width, height: height).smoothed()
        return pixels.withUnsafeBufferPointer { pixels in
            max(
                median(of: widths(in: pixels, width: width, height: height, step: 1)),
                median(of: widths(in: pixels, width: width, height: height, step: width)))
        }
    }

    /// Measures the strong edges met in one direction.
    ///
    /// - Parameters:
    ///   - pixels: The greys, row by row.
    ///   - width: The pixels in a row.
    ///   - height: The number of rows.
    ///   - step: How far apart in `pixels` two neighbours in that direction are: 1 along a row, `width` down a column.
    /// - Returns: The width of each edge: its contrast over its steepest step.
    private static func widths(
        in pixels: UnsafeBufferPointer<Float>, width: Int, height: Int, step: Int
    ) -> [Float] {
        var widths: [Float] = []
        // The edges of the image are left out, as they can show some of the table.
        for y in stride(from: height / 20, to: height - height / 20, by: 3) {
            for x in stride(from: width / 20, to: width - width / 20, by: 3) {
                let place = y * width + x
                // Most places are plain paper, which this tells quickly.
                guard abs(pixels[place + 2 * step] - pixels[place - 2 * step]) >= 12 else { continue }
                var steepest: Float = 0
                var offset = 0
                for candidate in -4...4 {
                    let next = place + candidate * step
                    let slope = abs(pixels[next + step] - pixels[next - step]) / 2
                    if slope > steepest {
                        steepest = slope
                        offset = candidate
                    }
                }
                // An edge counts where it is steepest, so that a wide one does not count more often.
                guard abs(offset) <= 1 else { continue }
                let middle = place + offset * step
                let rise = pixels[middle + step] > pixels[middle - step] ? step : -step
                let contrast =
                    climb(in: pixels, from: middle, by: rise, sign: 1)
                    + climb(in: pixels, from: middle, by: -rise, sign: -1)
                if contrast >= smallestContrast { widths.append(contrast / steepest) }
            }
        }
        return widths
    }

    /// Follows an edge for as long as the grey goes on changing the same way, over 10 pixels at most.
    ///
    /// - Parameters:
    ///   - pixels: The greys, row by row.
    ///   - start: Where the edge is steepest.
    ///   - step: How far apart in `pixels` two neighbours in that direction are, negative to go back.
    ///   - sign: 1 when it gets lighter, -1 when it gets darker.
    /// - Returns: How much the grey changed.
    private static func climb(
        in pixels: UnsafeBufferPointer<Float>, from start: Int, by step: Int, sign: Float
    ) -> Float {
        var last = pixels[start]
        for distance in 1...10 {
            let next = pixels[start + distance * step]
            if (next - last) * sign <= 0 { break }
            last = next
        }
        return abs(last - pixels[start])
    }

    private static func median(of widths: [Float]) -> CGFloat {
        guard widths.count >= fewestEdges else { return .infinity }
        return CGFloat(widths.sorted()[widths.count / 2])
    }
}
