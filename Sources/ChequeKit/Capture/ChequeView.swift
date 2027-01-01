import CoreGraphics
import Foundation

/// How a cheque shows in one frame: where it is, how bright its paper is and when it was seen.
struct ChequeView: Sendable {
    let corners: ChequeCorners
    let frameSize: CGSize
    /// The median grey of the cheque, from 0 (black) to 255 (white), which is that of its paper: ink covers far less.
    let brightness: Int
    /// When the frame was taken, in seconds of the source's own clock.
    let time: TimeInterval
    /// Whether the cheque shows its front while its back is wanted.
    var showsFront = false
    /// How wide the edges of the print and the writing are, from ``EdgeWidth``, or `nil` when another issue left it
    /// unmeasured.
    var edgeWidth: CGFloat?
}

extension ChequeView {
    /// Finds the cheque in a frame. It is `nil` when the frame shows no document that could be one.
    ///
    /// The edges are measured only when nothing else is wrong with the view: a cheque that is far or dark would look
    /// blurred too, and the user can only change one thing at a time.
    ///
    /// - Parameters:
    ///   - frame: The frame.
    ///   - front: The front of the cheque, when its back is wanted.
    /// - Throws: The error of Vision or Core Image when the frame cannot be processed.
    init?(in frame: SourceFrame, comparedWithFront front: SideSignature? = nil) throws {
        guard let corners = try ChequeDetector.corners(in: frame.image) else { return nil }
        self.corners = corners
        frameSize = CGSize(width: frame.image.width, height: frame.image.height)
        brightness = Self.brightness(of: frame.image, inside: corners)
        time = frame.time

        let isGood = Self.issues(of: self, after: nil, edgeWidth: .infinity).isEmpty
        guard front != nil || isGood else { return }
        let cheque = try PerspectiveCorrector.corrected(frame.image, corners: corners)
        if let front { showsFront = front.matches(SideSignature(cheque)) }
        if isGood, !showsFront { edgeWidth = EdgeWidth.measure(in: cheque) }
    }

    /// The median grey of points spread evenly over the cheque, taken from a small copy of the frame.
    private static func brightness(of image: CGImage, inside corners: ChequeCorners) -> Int {
        let width = min(image.width, 480)
        let height = max(1, image.height * width / image.width)
        let small = GreyImage(image, width: width, height: height)
        let scale = CGFloat(width) / CGFloat(image.width)
        let greys = (0..<14).flatMap { row in
            (0..<32).map { column in
                let point = corners.point(across: (CGFloat(column) + 0.5) / 32, down: (CGFloat(row) + 0.5) / 14)
                // Rows of a grey image run from the top, while corners are measured from the bottom.
                return small.grey(x: Int(point.x * scale), y: height - 1 - Int(point.y * scale))
            }
        }
        return greys.sorted()[greys.count / 2]
    }
}

// MARK: - Quality Issues

extension ChequeView {
    /// The part of the frame's width the cheque must fill. Frames of real cheques that could be read filled 0.69 or more.
    static let smallestFill: CGFloat = 0.6

    /// The width over the height a cheque can show. Frames of real cheques showed 2.2 to 2.4, and a tilted camera
    /// changes that.
    static let shapes: ClosedRange<CGFloat> = 1.9...2.9

    /// How far from parallel two opposite sides may be, in degrees.
    ///
    /// Under a shadow on a light table, Vision can place a corner well inside the cheque, which would cut off a part of
    /// it. Its sides were then 9 or more degrees from parallel, against 5 at most around whole cheques held by hand.
    static let largestSkew: CGFloat = 7

    /// How close to the edge of the frame a corner may be, as a part of the frame's width.
    ///
    /// Vision places a corner of a cheque that runs out of the frame at its edge, or up to 0.01 inside it.
    static let edgeMargin: CGFloat = 0.02

    /// The brightness a cheque may have. Frames of real cheques that could be read had 116 to 218.
    static let brightnesses = 80...240

    /// How fast the cheque may move across the frame, in widths of the cheque a second.
    ///
    /// On an iPhone 13 Pro, frames lost detail little by little as the cheque moved faster, about a quarter of it above
    /// 0.25. This limit is a compromise: a cheque held by hand stays below it most of the time.
    static let highestSpeed: CGFloat = 0.15

    /// The quality issues of a frame.
    ///
    /// - Parameters:
    ///   - view: The cheque in the frame, or `nil` when there is none.
    ///   - previous: The cheque in the frame before it, to tell whether it moves, or `nil` when there is none.
    ///   - largestEdgeWidth: The widest its edges may be, from ``EdgeWidth/Limits``.
    /// - Returns: The issues, or an empty set when the view is good enough.
    static func issues(
        of view: ChequeView?, after previous: ChequeView?, edgeWidth largestEdgeWidth: CGFloat
    ) -> Set<QualityIssue> {
        guard let view else { return [.chequeNotFound] }
        var issues: Set<QualityIssue> = []
        // A cheque that runs out of the frame does not show its own shape, so its place is checked before its shape.
        if view.fill >= smallestFill, view.reachesEdge {
            issues.insert(.cutOff)
        } else if !shapes.contains(view.shape) || view.skew > largestSkew {
            return [.chequeNotFound]
        } else if view.fill < smallestFill {
            issues.insert(.tooFar)
        }
        if view.brightness < brightnesses.lowerBound { issues.insert(.tooDark) }
        if view.brightness > brightnesses.upperBound { issues.insert(.tooBright) }
        if view.showsFront { issues.insert(.notTurnedOver) }
        if let edgeWidth = view.edgeWidth, edgeWidth > largestEdgeWidth { issues.insert(.blurred) }
        if let previous, view.speed(since: previous) > highestSpeed { issues.insert(.moving) }
        return issues
    }

    /// Tells whether a photo shows a cheque without any issue. A single photo cannot tell whether the cheque moves.
    ///
    /// - Parameters:
    ///   - photo: The photo.
    ///   - largestEdgeWidth: The widest the edges of the cheque may be.
    ///   - find: Finds the cheque in it.
    /// - Returns: Whether the photo has no issue; `false` when it cannot be processed.
    static func hasNoIssues(
        inPhoto photo: CGImage, edgeWidth largestEdgeWidth: CGFloat, view find: (SourceFrame) throws -> ChequeView?
    ) -> Bool {
        do {
            let view = try find(SourceFrame(image: photo, interruptions: 0, time: 0))
            return issues(of: view, after: nil, edgeWidth: largestEdgeWidth).isEmpty
        } catch {
            return false
        }
    }

    private var points: [CGPoint] {
        [corners.topLeft, corners.topRight, corners.bottomRight, corners.bottomLeft]
    }

    /// The width of the cheque in pixels, as its top and bottom edges on average.
    private var width: CGFloat {
        (Self.distance(corners.topLeft, corners.topRight) + Self.distance(corners.bottomLeft, corners.bottomRight)) / 2
    }

    private var fill: CGFloat { width / frameSize.width }

    private var shape: CGFloat {
        let left = Self.distance(corners.topLeft, corners.bottomLeft)
        let right = Self.distance(corners.topRight, corners.bottomRight)
        return width / ((left + right) / 2)
    }

    /// How far from parallel the opposite sides are, in degrees: the larger of the two pairs.
    private var skew: CGFloat {
        func angle(_ start: CGPoint, _ end: CGPoint) -> CGFloat { atan2(end.y - start.y, end.x - start.x) }
        let lengthwise = angle(corners.topLeft, corners.topRight) - angle(corners.bottomLeft, corners.bottomRight)
        let crosswise = angle(corners.bottomLeft, corners.topLeft) - angle(corners.bottomRight, corners.topRight)
        return max(abs(lengthwise), abs(crosswise)) * 180 / .pi
    }

    private var reachesEdge: Bool {
        let margin = Self.edgeMargin * frameSize.width
        let inside = CGRect(origin: .zero, size: frameSize).insetBy(dx: margin, dy: margin)
        return !points.allSatisfy(inside.contains)
    }

    /// The speed of the corner that moved most since `previous`, in widths of the cheque a second.
    private func speed(since previous: ChequeView) -> CGFloat {
        let seconds = time - previous.time
        guard seconds > 0 else { return 0 }
        let farthest = zip(points, previous.points).map(Self.distance).max() ?? 0
        return farthest / width / seconds
    }

    private static func distance(_ start: CGPoint, _ end: CGPoint) -> CGFloat {
        hypot(end.x - start.x, end.y - start.y)
    }
}
