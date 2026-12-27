import CoreGraphics
import Testing

@testable import ChequeKit

struct SideSignatureTests {
    /// Where the print of a made-up front and back is, as parts of the cheque's width and height.
    private static let front = [
        CGRect(x: 0.05, y: 0.85, width: 0.6, height: 0.08), CGRect(x: 0.1, y: 0.4, width: 0.2, height: 0.2),
        CGRect(x: 0.55, y: 0.3, width: 0.35, height: 0.05), CGRect(x: 0.05, y: 0.06, width: 0.7, height: 0.06),
    ]
    private static let back = [
        CGRect(x: 0.75, y: 0.2, width: 0.15, height: 0.5), CGRect(x: 0.3, y: 0.7, width: 0.3, height: 0.05),
    ]

    @Test("Knows the same side again when it is smaller, dimmer and lit from one end")
    func matchesSameSide() {
        // GIVEN
        let front = SideSignature(Self.cheque(Self.front))

        // WHEN
        let later = SideSignature(Self.cheque(Self.front, width: 1400, paper: 0.4...0.7))

        // THEN
        #expect(front.matches(later))
    }

    @Test("Knows the same side again when it is upside down")
    func matchesTurnedSide() {
        #expect(
            SideSignature(Self.cheque(Self.front)).matches(SideSignature(Self.cheque(Self.front, isUpsideDown: true))))
    }

    @Test("Tells the back from the front, either way up", arguments: [false, true])
    func tellsBackFromFront(isUpsideDown: Bool) {
        #expect(
            !SideSignature(Self.cheque(Self.front))
                .matches(SideSignature(Self.cheque(Self.back, isUpsideDown: isUpsideDown))))
    }

    @Test("Takes a blank side for another side")
    func tellsBlankFromFront() {
        #expect(!SideSignature(Self.cheque(Self.front)).matches(SideSignature(Self.cheque([]))))
    }

    @Test("Tells in a frame whether the cheque still shows its front")
    func comparesFrameWithFront() throws {
        // GIVEN
        let size = CGSize(width: 2000, height: 1125)
        let corners = ChequeView.make(frame: size).corners
        let frontPhoto = SyntheticPhoto.make(cheque: corners, size: size, marked: true)
        let backPhoto = SyntheticPhoto.make(cheque: corners, size: size)
        let front = SideSignature(try PerspectiveCorrector.corrected(frontPhoto, corners: corners))

        // WHEN
        func showsFront(_ photo: CGImage) throws -> Bool? {
            try ChequeView(in: SourceFrame(image: photo, interruptions: 0, time: 0), comparedWithFront: front)?
                .showsFront
        }

        // THEN
        #expect(try showsFront(frontPhoto) == true)
        #expect(try showsFront(backPhoto) == false)
    }

    // MARK: - Cheque

    /// Draws a cheque with print in `marks`, on paper whose grey goes from one end of `paper` to the other.
    private static func cheque(
        _ marks: [CGRect], width: Int = 2100, paper: ClosedRange<CGFloat> = 0.9...0.9, isUpsideDown: Bool = false
    ) -> CGImage {
        let height = width * 3 / 7
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        if isUpsideDown {
            context.translateBy(x: CGFloat(width), y: CGFloat(height))
            context.rotate(by: .pi)
        }
        context.scaleBy(x: CGFloat(width), y: CGFloat(height))
        for column in 0..<20 {
            let grey = paper.lowerBound + (paper.upperBound - paper.lowerBound) * CGFloat(column) / 19
            context.setFillColor(gray: grey, alpha: 1)
            context.fill(CGRect(x: CGFloat(column) / 20, y: 0, width: 0.05, height: 1))
        }
        context.setFillColor(gray: 0, alpha: 0.6)
        context.fill(marks)
        return context.makeImage()!
    }
}
