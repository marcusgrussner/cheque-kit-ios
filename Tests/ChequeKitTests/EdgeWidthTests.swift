import CoreGraphics
import Testing

@testable import ChequeKit

struct EdgeWidthTests {
    @Test("Measures edges a few pixels wide on a sharp cheque, whatever its size", arguments: [1500, 2400, 3600])
    func measuresSharpEdges(width: Int) {
        #expect(EdgeWidth.measure(in: Self.cheque(width: width)) < EdgeWidth.Limits.front.photo)
    }

    @Test("Measures how far a blur spreads the edges", arguments: [(2, 5.0), (3, 7.5)] as [(Float, CGFloat)])
    func measuresBlur(radius: Float, expected: CGFloat) {
        // GIVEN
        let blurred = SyntheticPhoto.blurred(Self.cheque(), radius: radius)

        // WHEN
        let width = EdgeWidth.measure(in: blurred)

        // THEN
        // The steepest step of an edge blurred by a Gaussian is its contrast over 2.5 times the radius.
        #expect(abs(width - expected) < 1)
    }

    @Test("Tells a cheque smeared in one direction only")
    func measuresSmear() {
        let smeared = SyntheticPhoto.smeared(Self.cheque(), radius: 8)
        #expect(EdgeWidth.measure(in: smeared) > EdgeWidth.Limits.back.frame)
    }

    @Test("Measures the same in a dim photo", arguments: [0, 2] as [Float])
    func ignoresLight(radius: Float) {
        // GIVEN
        let lit = SyntheticPhoto.blurred(Self.cheque(), radius: radius)
        let dim = SyntheticPhoto.blurred(Self.cheque(light: 0.5), radius: radius)

        // WHEN / THEN
        #expect(abs(EdgeWidth.measure(in: lit) - EdgeWidth.measure(in: dim)) < 0.5)
    }

    @Test("Finds no edges on a blank cheque")
    func findsNoEdges() {
        #expect(EdgeWidth.measure(in: Self.cheque(printed: false)) == .infinity)
    }

    /// A cheque that fills its image.
    private static func cheque(width: Int = 2400, printed: Bool = true, light: CGFloat = 1) -> CGImage {
        let size = CGSize(width: width, height: width * 3 / 7)
        let corners = ChequeCorners(
            topLeft: CGPoint(x: 0, y: size.height), topRight: CGPoint(x: size.width, y: size.height),
            bottomRight: CGPoint(x: size.width, y: 0), bottomLeft: .zero)
        return SyntheticPhoto.make(cheque: corners, size: size, printed: printed, light: light)
    }
}
