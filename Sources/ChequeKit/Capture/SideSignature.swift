import CoreGraphics

/// What one side of a cheque looks like at a glance, to tell whether a cheque has been turned over.
///
/// It is a small grey copy of the side with the slow changes of light across it taken out. It tells the front from the
/// back, but not one cheque from another: the fronts of two cheques of the same bank look alike.
struct SideSignature: Sendable {
    /// How alike two images must be, from -1 to 1, to show the same side.
    ///
    /// Images of the front of the same cheque scored 0.59 or more, and a front against a back, or against a front the
    /// other way up, 0.25 or less.
    static let smallestLikeness: Float = 0.4

    private static let width = 70
    private static let height = 30
    /// How far around a pixel its light is measured.
    private static let lightRadius = 7

    /// The pixels, with zero mean and unit length over all of them.
    private let pixels: [Float]

    /// Creates the signature of the side in `cheque`, an image cropped to the cheque and straightened.
    init(_ cheque: CGImage) {
        let image = GreyImage(cheque, width: Self.width, height: Self.height)
        var pixels: [Float] = []
        // The edges are left out, as they can show some of the table.
        for y in 2..<Self.height - 2 {
            for x in 2..<Self.width - 2 {
                pixels.append(Float(image.grey(x: x, y: y)) - Self.light(in: image, x: x, y: y))
            }
        }
        let mean = pixels.reduce(0, +) / Float(pixels.count)
        let length = pixels.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }.squareRoot()
        // A blank image looks like nothing.
        self.pixels = pixels.map { length > 0 ? ($0 - mean) / length : 0 }
    }

    /// Whether `other` shows the same side, either way up.
    func matches(_ other: SideSignature) -> Bool {
        max(likeness(to: other.pixels), likeness(to: other.pixels.reversed())) >= Self.smallestLikeness
    }

    private func likeness(to other: some Sequence<Float>) -> Float {
        zip(pixels, other).reduce(0) { $0 + $1.0 * $1.1 }
    }

    /// The mean grey around a pixel.
    private static func light(in image: GreyImage, x: Int, y: Int) -> Float {
        let rows = max(0, y - lightRadius)...min(height - 1, y + lightRadius)
        let columns = max(0, x - lightRadius)...min(width - 1, x + lightRadius)
        let sum = rows.reduce(0) { sum, row in columns.reduce(sum) { $0 + image.grey(x: $1, y: row) } }
        return Float(sum) / Float(rows.count * columns.count)
    }
}
