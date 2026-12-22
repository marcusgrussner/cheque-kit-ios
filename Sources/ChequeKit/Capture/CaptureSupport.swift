import AVFoundation
import CoreMedia

/// Decides whether a camera gives frames large enough to read, as ADR-0005 requires.
///
/// Reading needs about 300 dpi across the cheque (ADR-0004), which a frame of 3840 by 2160 gives with the cheque
/// filling most of its width; a 1080p frame is too coarse. What counts is the size of the frames the camera delivers,
/// not whether it offers a preset by that name, so any format at least that large, either way up, is readable. A camera
/// without one is unsupported, rather than read at a resolution the decoder cannot handle.
enum CaptureSupport {
    /// The smallest frame the reader can read, in landscape.
    static let minimumDimensions = CMVideoDimensions(width: 3840, height: 2160)

    /// The longest exposure that keeps the bars of a hand-held frame from smearing into each other.
    static let longestSteadyExposure = CMTime(value: 1, timescale: 250)

    /// Whether a camera has a format whose frames are large enough to read.
    static func isSupported(_ camera: AVCaptureDevice) -> Bool {
        smallestReadable(among: camera.formats.map { CMVideoFormatDescriptionGetDimensions($0.formatDescription) })
            != nil
    }

    /// Whether frames of these dimensions are large enough to read, either way up.
    static func isReadable(_ dimensions: CMVideoDimensions) -> Bool {
        let longSide = max(dimensions.width, dimensions.height)
        let shortSide = min(dimensions.width, dimensions.height)
        return longSide >= minimumDimensions.width && shortSide >= minimumDimensions.height
    }

    /// The smallest frame size, by area, that is large enough to read: the fastest frames to read at the resolution the
    /// reader needs.
    ///
    /// - Parameter sizes: The frame sizes of a camera's formats.
    /// - Returns: The smallest readable size, or `nil` when none is readable.
    static func smallestReadable(among sizes: [CMVideoDimensions]) -> CMVideoDimensions? {
        sizes.filter(isReadable).min { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }
    }

    /// The limit to set on a camera's exposure: ``longestSteadyExposure``, or the nearest one its format allows, since
    /// the camera raises an exception for an exposure outside its format's range.
    ///
    /// - Parameters:
    ///   - shortest: The shortest exposure of the camera's format.
    ///   - longest: The longest exposure of the camera's format.
    /// - Returns: The limit, always within the format's range.
    static func exposureLimit(shortest: CMTime, longest: CMTime) -> CMTime {
        CMTimeMinimum(CMTimeMaximum(longestSteadyExposure, shortest), longest)
    }
}
