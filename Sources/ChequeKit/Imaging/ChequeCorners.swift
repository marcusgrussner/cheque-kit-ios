import CoreGraphics

/// The four corners of a cheque in an image, in pixels, with the origin at the image's bottom-left corner.
///
/// Vision and Core Image place the origin there too, so corners pass between them without flipping.
struct ChequeCorners: Equatable, Sendable {
    let topLeft: CGPoint
    let topRight: CGPoint
    let bottomRight: CGPoint
    let bottomLeft: CGPoint

    /// The point `across` of the way from the left edge and `down` of the way from the top edge, by bilinear
    /// interpolation between the corners.
    func point(across: CGFloat, down: CGFloat) -> CGPoint {
        let top = CGPoint(
            x: topLeft.x + (topRight.x - topLeft.x) * across, y: topLeft.y + (topRight.y - topLeft.y) * across)
        let bottom = CGPoint(
            x: bottomLeft.x + (bottomRight.x - bottomLeft.x) * across,
            y: bottomLeft.y + (bottomRight.y - bottomLeft.y) * across)
        return CGPoint(x: top.x + (bottom.x - top.x) * down, y: top.y + (bottom.y - top.y) * down)
    }
}
