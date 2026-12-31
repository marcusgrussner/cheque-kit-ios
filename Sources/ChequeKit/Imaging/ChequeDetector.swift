import CoreGraphics
import Vision

/// Finds a cheque in a photo.
///
/// Vision's document detector looks for a sheet of paper rather than for four straight edges, so it also finds a cheque
/// on a light table or under a shadow, where the edges barely show. It does not work on the simulator, where it answers
/// with places that have nothing to do with the photo, so the simulator still looks for four straight edges.
enum ChequeDetector {
    /// How sure Vision must be, from 0 to 1. It names a place even when it sees no document, and is then rarely this sure.
    static let smallestConfidence: VNConfidence = 0.5

    /// The short side over the long side a cheque can show: it is 75 / 175 ≈ 0.43, and a tilted camera or a cheque cut
    /// off at the edge of the photo changes that.
    static let shapes: ClosedRange<CGFloat> = 0.3...0.6

    /// Returns the corners of the cheque-shaped document in `image`, or `nil` when there is none.
    ///
    /// An image cropped to the cheque has no edges to find, so an image with a cheque's shape is taken whole.
    static func corners(in image: CGImage) throws -> ChequeCorners? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        func pixels(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * width, y: point.y * height)
        }
        if let document = try document(in: image), document.confidence >= smallestConfidence {
            let corners = ChequeCorners(
                topLeft: pixels(document.topLeft),
                topRight: pixels(document.topRight),
                bottomRight: pixels(document.bottomRight),
                bottomLeft: pixels(document.bottomLeft)
            )
            if shapes.contains(shape(of: corners)) { return corners }
        }

        guard abs(width / height - ChequeSize.aspectRatio) < 0.1 * ChequeSize.aspectRatio else { return nil }
        return ChequeCorners(
            topLeft: CGPoint(x: 0, y: height),
            topRight: CGPoint(x: width, y: height),
            bottomRight: CGPoint(x: width, y: 0),
            bottomLeft: .zero
        )
    }

    private static func document(in image: CGImage) throws -> VNRectangleObservation? {
        #if targetEnvironment(simulator)
            let request = VNDetectRectanglesRequest()
            request.minimumAspectRatio = Float(shapes.lowerBound)
            request.maximumAspectRatio = Float(shapes.upperBound)
            request.quadratureTolerance = 30
            request.minimumSize = 0.2
        #else
            let request = VNDetectDocumentSegmentationRequest()
        #endif
        try VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.first
    }

    /// The height over the width, each the mean of two opposite sides.
    private static func shape(of corners: ChequeCorners) -> CGFloat {
        func distance(_ start: CGPoint, _ end: CGPoint) -> CGFloat { hypot(end.x - start.x, end.y - start.y) }
        let width = distance(corners.topLeft, corners.topRight) + distance(corners.bottomLeft, corners.bottomRight)
        let height = distance(corners.topLeft, corners.bottomLeft) + distance(corners.topRight, corners.bottomRight)
        return width > 0 ? height / width : 0
    }
}
