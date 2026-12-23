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

    /// The most pixels a photo may have: enough for every 12-megapixel camera, whichever shape its photos have.
    ///
    /// A photo of 48 megapixels would take about 190 MB in memory, and no such photo has been read yet.
    static let largestPhotoArea = 16_000_000

    /// What sets apart the camera formats that share a frame size.
    struct FormatTraits {
        /// Whether the format films at 30 frames a second or more.
        var isFastEnough = true
        /// Whether its frames have 8 bits per colour. The others film in HDR, which the reader has not been tried on.
        var isEightBit = true
        /// The size of the photo it takes.
        var photo: CMVideoDimensions
        /// Whether its photos get the camera's better processing.
        var hasHighPhotoQuality = false

        /// What to compare formats by, most important first.
        fileprivate var rank: [Int] {
            [isFastEnough ? 1 : 0, isEightBit ? 1 : 0, area(photo), hasHighPhotoQuality ? 1 : 0]
        }
    }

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
        sizes.filter(isReadable).min { area($0) < area($1) }
    }

    /// The photo size to ask for: the largest within ``largestPhotoArea``, or the smallest when all are larger.
    ///
    /// - Parameter sizes: The photo sizes a camera's format allows.
    /// - Returns: One of `sizes`, or `nil` when there is none.
    static func photoSize(among sizes: [CMVideoDimensions]) -> CMVideoDimensions? {
        sizes.filter { area($0) <= largestPhotoArea }.max { area($0) < area($1) } ?? sizes.min { area($0) < area($1) }
    }

    /// The position of the best format for frames and a photo, the first one when several are as good.
    ///
    /// - Parameter formats: The traits of formats that share a frame size.
    /// - Returns: The position in `formats`, or `nil` when it is empty.
    static func bestFormat(among formats: [FormatTraits]) -> Int? {
        formats.indices.reduce(nil) { best, index in
            guard let best else { return index }
            return formats[best].rank.lexicographicallyPrecedes(formats[index].rank) ? index : best
        }
    }

    private static func area(_ dimensions: CMVideoDimensions) -> Int {
        Int(dimensions.width) * Int(dimensions.height)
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
