import CoreGraphics
import Foundation
import Testing

@_spi(Experimental) @testable import ChequeKit

struct ChequeViewTests {
    // MARK: - Issues

    @Test("Has no issues for a cheque that is whole, close, lit and still")
    func hasNoIssues() {
        #expect(ChequeView.issues(of: .make(), after: .make(time: -0.1)) == [])
    }

    @Test("Says when there is no cheque")
    func reportsMissingCheque() {
        #expect(ChequeView.issues(of: nil, after: .make()) == [.chequeNotFound])
    }

    @Test("Takes a rectangle of another shape for no cheque, whatever its size", arguments: [500, 1700] as [CGFloat])
    func rejectsOtherShapes(width: CGFloat) {
        // GIVEN
        let square = ChequeView.make(width: width, height: width, frame: CGSize(width: 2400, height: 2000))

        // WHEN / THEN
        #expect(ChequeView.issues(of: square, after: nil) == [.chequeNotFound])
    }

    @Test("Takes corners that would cut off a part of the cheque for no cheque", arguments: [(60, false), (200, true)])
    func rejectsSkewedCorners(inset: CGFloat, isRejected: Bool) {
        // GIVEN
        let whole = ChequeView.make().corners
        let corners = ChequeCorners(
            topLeft: whole.topLeft, topRight: whole.topRight, bottomRight: whole.bottomRight,
            bottomLeft: CGPoint(x: whole.bottomLeft.x + inset, y: whole.bottomLeft.y))
        let view = ChequeView(
            corners: corners, frameSize: CGSize(width: 2000, height: 1125), brightness: 200, time: 0)

        // WHEN / THEN
        #expect(ChequeView.issues(of: view, after: nil) == (isRejected ? [.chequeNotFound] : []))
    }

    @Test("Asks to come closer when the cheque fills too little of the frame")
    func reportsFarCheque() {
        #expect(ChequeView.issues(of: .make(width: 1100), after: nil) == [.tooFar])
    }

    @Test("Says when the cheque reaches the edge of the frame, even if that changes its shape")
    func reportsCutOffCheque() {
        #expect(ChequeView.issues(of: .make(width: 1990), after: nil) == [.cutOff])
        #expect(ChequeView.issues(of: .make(width: 1300, height: 750, left: 0), after: nil) == [.cutOff])
    }

    @Test("Says when the cheque is too dark or too bright", arguments: [(40, QualityIssue.tooDark), (250, .tooBright)])
    func reportsLight(brightness: Int, issue: QualityIssue) {
        #expect(ChequeView.issues(of: .make(brightness: brightness), after: nil) == [issue])
    }

    @Test("Tells a moving cheque by its speed, not by how far it is from the frame before")
    func reportsMovement() {
        // GIVEN
        let start = ChequeView.make(left: 100, time: 0)

        // WHEN / THEN
        #expect(ChequeView.issues(of: .make(left: 260, time: 0.1), after: start) == [.moving])
        #expect(ChequeView.issues(of: .make(left: 260, time: 2), after: start) == [])
        #expect(ChequeView.issues(of: .make(left: 260, time: 0), after: start) == [])
    }

    // MARK: - Finding the Cheque

    @Test("Finds the cheque in a frame, with the brightness of its paper and not of the table")
    func findsCheque() throws {
        // GIVEN
        let corners = Self.corners(left: 200, right: 1800)
        let photo = SyntheticPhoto.make(cheque: corners, background: 0.1, size: CGSize(width: 2000, height: 1125))
        let frame = SourceFrame(image: photo, interruptions: 0, time: 3)

        // WHEN
        let view = try #require(try ChequeView(in: frame))

        // THEN
        #expect(view.corners.maximumDistance(to: corners) < 20)
        #expect((200...235).contains(view.brightness))
        #expect(view.time == 3)
        #expect(ChequeView.issues(of: view, after: nil) == [])
    }

    @Test("Finds no cheque in an empty frame")
    func findsNoCheque() throws {
        let photo = SyntheticPhoto.make(cheque: nil)
        #expect(try ChequeView(in: SourceFrame(image: photo, interruptions: 0, time: 0)) == nil)
    }

    @Test("Says when a cheque in a frame runs out of it")
    func reportsChequeOutOfFrame() throws {
        // GIVEN
        let photo = SyntheticPhoto.make(
            cheque: Self.corners(left: 500, right: 2300), size: CGSize(width: 2000, height: 1125))

        // WHEN
        let view = try ChequeView(in: SourceFrame(image: photo, interruptions: 0, time: 0))

        // THEN
        #expect(ChequeView.issues(of: view, after: nil) == [.cutOff])
    }

    /// The corners of a straight cheque in the middle of a frame 1,125 pixels tall.
    private static func corners(left: CGFloat, right: CGFloat) -> ChequeCorners {
        let height = (right - left) / ChequeSize.aspectRatio
        let bottom = (1125 - height) / 2
        return ChequeCorners(
            topLeft: CGPoint(x: left, y: bottom + height), topRight: CGPoint(x: right, y: bottom + height),
            bottomRight: CGPoint(x: right, y: bottom), bottomLeft: CGPoint(x: left, y: bottom))
    }
}
