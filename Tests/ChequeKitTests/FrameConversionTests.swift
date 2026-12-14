import CoreGraphics
import CoreVideo
import Testing

@testable import ChequeKit

struct FrameConversionTests {
    @Test("Converts a camera frame into an image the reader reads")
    func convertsFrameForReading() async throws {
        // GIVEN
        let photo = SyntheticSpecimen.photo(
            of: SyntheticSpecimen.make(), at: Self.corners, size: CGSize(width: Self.width, height: Self.height))
        let frame = try Self.bgraPixelBuffer(drawing: photo)
        try #require(CVPixelBufferGetBytesPerRow(frame) > Self.width * 4, "rows must be padded to exercise the stride")

        // WHEN
        let image = try #require(FrameConversion.image(from: frame))
        let reading = try await ChequeReader().read(image)

        // THEN
        #expect(image.width == Self.width)
        #expect(image.height == Self.height)
        #expect(reading.line == (try CMC7Line(parsing: Fixtures.specimenLine)))
    }

    // MARK: - Frame

    /// A width whose rows of four bytes per pixel are not a multiple of 64 bytes, so Core Video pads each row.
    private static let width = 3838
    private static let height = 2160

    private static let corners = ChequeCorners(
        topLeft: CGPoint(x: 360, y: 1900), topRight: CGPoint(x: 3480, y: 1960),
        bottomRight: CGPoint(x: 3640, y: 520), bottomLeft: CGPoint(x: 200, y: 600))

    /// Draws `image` into a pixel buffer laid out as the camera delivers frames: 32-bit BGRA, one plane.
    private static func bgraPixelBuffer(drawing image: CGImage) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            nil, image.width, image.height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true]
                as CFDictionary, &buffer)
        let pixelBuffer = try #require(status == kCVReturnSuccess ? buffer : nil)

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        let context = try #require(
            CGContext(
                data: CVPixelBufferGetBaseAddress(pixelBuffer), width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return pixelBuffer
    }
}
