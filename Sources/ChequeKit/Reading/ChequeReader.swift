import CoreGraphics

/// Reads the CMC-7 line of a cheque in a photo.
///
/// ```swift
/// let reading = try await ChequeReader().read(photo)
/// if reading.isVerified {
///     // All three check digits match.
/// }
/// ```
public struct ChequeReader: Sendable {
    /// The reason a photo could not be read.
    public enum ReadError: Error, Hashable {
        /// The photo shows no cheque.
        case chequeNotFound

        /// The photo shows a cheque, but no well-formed CMC-7 line could be read on it.
        case lineNotFound
    }

    /// A cheque found in a photo, straightened, together with the reading of its CMC-7 line.
    @_spi(Experimental) public struct ReadCheque: Sendable {
        /// The cheque alone, cropped to its edges, upright and with its perspective corrected.
        public let image: CGImage
        /// The CMC-7 reading, verified or unverified.
        public let reading: CMC7Reading
    }

    /// Creates a reader.
    public init() {}

    /// Reads the CMC-7 line of the cheque in a photo.
    ///
    /// The reader finds the cheque, straightens it and decodes its CMC-7 line, trying small rotations until the line
    /// passes its check digits at two neighbouring angles. When no rotation gives such a reading, as on a blurred photo,
    /// it matches the shapes of whole characters instead and accepts only a clear match that passes its check digits.
    /// Otherwise it returns the first unverified reading as read, never correcting a digit, and the host app decides
    /// what to do with it.
    ///
    /// The work runs off the caller's actor, so calling it from the main actor does not block the interface.
    ///
    /// - Parameter photo: A photo of the front of a cheque, at about 300 dpi or more across the cheque.
    /// - Returns: The CMC-7 reading, verified or unverified.
    /// - Throws: ``ReadError/chequeNotFound`` when the photo shows no cheque, ``ReadError/lineNotFound`` when no
    ///   well-formed line can be read, or the error of Vision or Core Image when the photo cannot be processed.
    @concurrent
    public func read(_ photo: CGImage) async throws -> CMC7Reading {
        try await readCheque(in: photo).reading
    }

    /// Reads the cheque in a photo as ``read(_:)`` does, and also returns the straightened image it read.
    ///
    /// - Parameter photo: A photo of the front of a cheque, at about 300 dpi or more across the cheque.
    /// - Returns: The cheque's image and its reading.
    /// - Throws: The same errors as ``read(_:)``.
    @concurrent
    @_spi(Experimental) public func readCheque(in photo: CGImage) async throws -> ReadCheque {
        guard let corners = try ChequeDetector.corners(in: photo) else { throw ReadError.chequeNotFound }
        let corrected = try PerspectiveCorrector.corrected(photo, corners: corners)
        // Detected corners can sit a few pixels outside the cheque: trim 1% of each edge so that no background is left
        // for a rotation to slant into the band.
        let bounds = CGRect(x: 0, y: 0, width: corrected.width, height: corrected.height)
        let cheque =
            corrected.cropping(to: bounds.insetBy(dx: bounds.width / 100, dy: bounds.height / 100)) ?? corrected
        return ReadCheque(image: corrected, reading: try Self.reading(of: cheque))
    }

    /// Reads the CMC-7 line of a straightened cheque, after 1% of each edge was trimmed.
    private static func reading(of cheque: CGImage) throws -> CMC7Reading {
        let strip = lineStrip(of: cheque)

        let reading = agreedReading { tenths in
            let image = GreyImage(rotated(strip, byDegrees: Double(tenths) / 10))
            guard let band = image.bandRows() else { return nil }
            let digits = CMC7Decoder.text(bars: image.bars(in: band)).filter { $0.isASCII && $0.isNumber }
            return (try? CMC7Line(parsing: digits)).map { CMC7Reading(line: $0) }
        }
        if let reading, reading.isVerified { return reading }
        // Blur can merge the bars that the search tells apart, so what it could not verify is matched as a whole.
        if let matched = matchedReading(in: GreyImage(strip)) { return matched }
        guard let reading else { throw ReadError.lineNotFound }
        return reading
    }

    /// The verified reading of a line too blurred for its bars to be told apart, if it can be trusted.
    ///
    /// - Parameter strip: The strip that ``lineStrip(of:)`` gives, after 1% of each edge of the cheque was trimmed.
    /// - Returns: A verified reading, or `nil`.
    static func matchedReading(in strip: GreyImage) -> CMC7Reading? {
        CMC7LineMatcher.reading(in: strip, pixelsPerMillimetre: Double(strip.width) / (ChequeSize.width * 0.98))
    }

    // MARK: - Line Strip

    /// The bottom quarter of a straightened cheque, in grey: the part the skew search rotates.
    ///
    /// The CMC-7 line lies 4 to 7 mm above the bottom edge of a cheque 75 mm tall, so the bottom quarter holds it with
    /// room for the 2° the search rotates by, which moves the ends of the line by under 4% of the cheque's height.
    /// Rotating only this strip, converted to grey once, costs a fraction of rotating the whole cheque in colour at
    /// each of the 41 angles.
    ///
    /// - Parameter cheque: A straightened image of a cheque, upright.
    /// - Returns: The strip in a grey colour space, as wide as `cheque`.
    static func lineStrip(of cheque: CGImage) -> CGImage {
        let top = cheque.height * 3 / 4
        let bottom =
            cheque.cropping(to: CGRect(x: 0, y: top, width: cheque.width, height: cheque.height - top)) ?? cheque
        guard
            let context = CGContext(
                data: nil, width: bottom.width, height: bottom.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return bottom }
        context.draw(bottom, in: CGRect(x: 0, y: 0, width: bottom.width, height: bottom.height))
        return context.makeImage() ?? bottom
    }

    // MARK: - Skew

    /// Searches rotations for a verified reading that a neighbouring rotation confirms, or else the first unverified
    /// reading.
    ///
    /// Each verified reading the search finds was one more chance for a misread to pass the check digits, so a
    /// verified reading counts only when the rotation 0.1° beside it reads the same line.
    ///
    /// - Parameter reading: The reading of the cheque rotated by a number of tenths of a degree, if any.
    /// - Returns: The first confirmed verified reading, else the first unverified reading, else `nil`.
    static func agreedReading(_ reading: (_ tenths: Int) -> CMC7Reading?) -> CMC7Reading? {
        var cache: [Int: CMC7Reading?] = [:]
        func cachedReading(_ tenths: Int) -> CMC7Reading? {
            if let known = cache[tenths] { return known }
            let new = reading(tenths)
            cache[tenths] = new
            return new
        }

        var unverified: CMC7Reading?
        for tenths in [0] + (1...20).flatMap({ [$0, -$0] }) {
            guard let candidate = cachedReading(tenths) else { continue }
            if candidate.isVerified {
                if [tenths - 1, tenths + 1].contains(where: { cachedReading($0) == candidate }) { return candidate }
            } else if unverified == nil {
                unverified = candidate
            }
        }
        return unverified
    }

    private static func rotated(_ image: CGImage, byDegrees degrees: Double) -> CGImage {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        guard degrees != 0,
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return image }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.translateBy(x: width / 2, y: height / 2)
        context.rotate(by: degrees * .pi / 180)
        context.draw(image, in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
        return context.makeImage() ?? image
    }
}
