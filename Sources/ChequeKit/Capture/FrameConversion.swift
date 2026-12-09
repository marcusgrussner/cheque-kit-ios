import CoreGraphics
import CoreVideo
import VideoToolbox

/// Turns the camera's frames into images the reader reads.
enum FrameConversion {
    /// Converts a camera frame into an image.
    ///
    /// - Parameter frame: A frame as the camera delivers it, such as 32-bit BGRA in one plane.
    /// - Returns: The image in the frame, or `nil` when it cannot be converted.
    static func image(from frame: CVPixelBuffer) -> CGImage? {
        var image: CGImage?
        guard VTCreateCGImageFromCVPixelBuffer(frame, options: nil, imageOut: &image) == noErr else { return nil }
        return image
    }
}
