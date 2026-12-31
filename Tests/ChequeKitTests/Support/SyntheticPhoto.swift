import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins

@testable import ChequeKit

/// Photos for imaging tests: a plain cheque-shaped card on a uniform background.
enum SyntheticPhoto {
    /// Draws a photo with a cheque at the given corners, or an empty background when `cheque` is `nil`.
    ///
    /// A `marked` cheque carries a dark mark near its top-left corner, to tell which way up it is.
    /// A `printed` cheque carries rows of dark strokes, with sharp edges in both directions.
    /// The `light` dims the whole photo, from 0 (black) to 1.
    /// A `shaded` photo has the shadow of a hand over its left half, with a hard edge.
    static func make(
        cheque: ChequeCorners?, background: CGFloat = 0.2, size: CGSize = CGSize(width: 2000, height: 1600),
        marked: Bool = false, printed: Bool = false, shaded: Bool = false, light: CGFloat = 1
    ) -> CGImage {
        let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(gray: background, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        if let cheque {
            context.setFillColor(red: 0.85, green: 0.88, blue: 0.95, alpha: 1)
            context.addLines(between: [cheque.topLeft, cheque.topRight, cheque.bottomRight, cheque.bottomLeft])
            context.closePath()
            context.fillPath()
            if marked {
                context.setFillColor(gray: 0, alpha: 1)
                context.addLines(between: [
                    cheque.point(across: 0.05, down: 0.1), cheque.point(across: 0.1, down: 0.1),
                    cheque.point(across: 0.1, down: 0.2), cheque.point(across: 0.05, down: 0.2),
                ])
                context.closePath()
                context.fillPath()
            }
        }
        if let cheque, printed {
            context.setFillColor(gray: 0.1, alpha: 1)
            for row in 0..<6 {
                for column in 0..<20 {
                    let across = 0.08 + CGFloat(column) * 0.042
                    let down = 0.15 + CGFloat(row) * 0.12
                    context.addLines(between: [
                        cheque.point(across: across, down: down), cheque.point(across: across + 0.02, down: down),
                        cheque.point(across: across + 0.02, down: down + 0.05),
                        cheque.point(across: across, down: down + 0.05),
                    ])
                    context.closePath()
                }
            }
            context.fillPath()
        }
        if light < 1 {
            context.setFillColor(gray: 0, alpha: 1 - light)
            context.fill(CGRect(origin: .zero, size: size))
        }
        if shaded {
            let shadow = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [CGColor(gray: 0, alpha: 0.5), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 1])!
            let start = CGPoint(x: size.width * 0.45, y: size.height / 2)
            context.drawLinearGradient(
                shadow, start: start, end: CGPoint(x: start.x + size.width * 0.05, y: start.y - size.width * 0.025),
                options: .drawsBeforeStartLocation)
        }
        return context.makeImage()!
    }

    /// Blurs a photo as a lens out of focus does, by a Gaussian of `radius` pixels.
    static func blurred(_ photo: CGImage, radius: Float) -> CGImage {
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = CIImage(cgImage: photo).clampedToExtent()
        filter.radius = radius
        return render(filter.outputImage!, like: photo)
    }

    /// Smears a photo along its rows, as a movement of the phone does.
    static func smeared(_ photo: CGImage, radius: Float) -> CGImage {
        let filter = CIFilter.motionBlur()
        filter.inputImage = CIImage(cgImage: photo).clampedToExtent()
        filter.radius = radius
        filter.angle = 0
        return render(filter.outputImage!, like: photo)
    }

    private static func render(_ image: CIImage, like photo: CGImage) -> CGImage {
        // Without colour management, the blur acts on the greys as stored, so that its effect on an edge is known.
        CIContext(options: [.workingColorSpace: NSNull()]).createCGImage(
            image, from: CGRect(x: 0, y: 0, width: photo.width, height: photo.height))!
    }
}

extension ChequeCorners {
    /// The largest distance, in pixels, between a corner and the matching corner of `other`.
    func maximumDistance(to other: ChequeCorners) -> CGFloat {
        zip(
            [topLeft, topRight, bottomRight, bottomLeft],
            [other.topLeft, other.topRight, other.bottomRight, other.bottomLeft]
        )
        .map { hypot($0.x - $1.x, $0.y - $1.y) }
        .max()!
    }
}

extension CGImage {
    /// The grey level, from 0 (black) to 1 (white), at the point `across` of the way from the left edge and `down`
    /// of the way from the top edge.
    func greyLevel(across: CGFloat, down: CGFloat) -> CGFloat {
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let x = Int(across * CGFloat(width - 1))
        let y = Int(down * CGFloat(height - 1))
        return CGFloat(pixels[y * width + x]) / 255
    }
}
