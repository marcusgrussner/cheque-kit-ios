import Accelerate
import CoreGraphics

/// A grey copy of an image for finding the CMC-7 line: one byte per pixel, from 0 (black) to 255 (white), rows from
/// the top.
struct GreyImage {
    let width: Int
    let height: Int
    private let pixels: [UInt8]

    init(_ image: CGImage) {
        self.init(image, width: image.width, height: image.height)
    }

    /// Creates a copy of `image` resized to `width` by `height` pixels.
    init(_ image: CGImage, width: Int, height: Int) {
        self.width = width
        self.height = height
        var pixels = [UInt8](repeating: 255, count: width * height)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        self.pixels = pixels
    }

    /// The grey of the pixel at `x`, `y`, or of the nearest pixel when it is outside the image.
    func grey(x: Int, y: Int) -> Int {
        Int(pixels[min(max(y, 0), height - 1) * width + min(max(x, 0), width - 1)])
    }

    /// The greys, row by row, each averaged with its neighbours to even out noise.
    func smoothed() -> [Float] {
        var bytes = pixels
        var greys = [Float](repeating: 0, count: pixels.count)
        var smoothed = greys
        let kernel: [Float] = [1, 2, 1, 2, 4, 2, 1, 2, 1].map { $0 / 16 }
        bytes.withUnsafeMutableBytes { bytes in
            greys.withUnsafeMutableBytes { greys in
                smoothed.withUnsafeMutableBytes { smoothed in
                    func buffer(_ memory: UnsafeMutableRawBufferPointer, bytesPerPixel: Int) -> vImage_Buffer {
                        vImage_Buffer(
                            data: memory.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width),
                            rowBytes: width * bytesPerPixel)
                    }
                    var source = buffer(bytes, bytesPerPixel: 1)
                    var middle = buffer(greys, bytesPerPixel: 4)
                    var result = buffer(smoothed, bytesPerPixel: 4)
                    vImageConvert_Planar8toPlanarF(&source, &middle, 255, 0, vImage_Flags(kvImageNoFlags))
                    vImageConvolve_PlanarF(
                        &middle, &result, nil, 0, 0, kernel, 3, 3, 0, vImage_Flags(kvImageEdgeExtend))
                }
            }
        }
        return smoothed
    }

    /// The rows of the CMC-7 line: the lowest run of rows that look like printed text, or `nil` when there is none.
    ///
    /// A row looks like printed text when ink covers more than 5% of it and less than 60%; a solid strip, such as
    /// background left at the edge of a cheque, does not.
    func bandRows() -> ClosedRange<Int>? {
        func isTextRow(_ y: Int) -> Bool {
            let ink = Double((0..<width).count { isInk(x: $0, y: y) }) / Double(width)
            return ink > 0.05 && ink < 0.6
        }
        var bottom = height - 1
        while bottom >= 0, !isTextRow(bottom) { bottom -= 1 }
        guard bottom >= 0 else { return nil }
        var top = bottom
        while top > 0, isTextRow(top - 1) { top -= 1 }
        return top...bottom
    }

    /// The bars across `rows`, left to right: runs of columns where ink covers more than 35% of the rows.
    func bars(in rows: ClosedRange<Int>) -> [Range<Int>] {
        var bars: [Range<Int>] = []
        var start: Int?
        for x in 0...width {
            let ink = x < width ? Double(rows.count { isInk(x: x, y: $0) }) / Double(rows.count) : 0
            if ink > 0.35, start == nil { start = x }
            if ink <= 0.35, let barStart = start {
                bars.append(barStart..<x)
                start = nil
            }
        }
        return bars
    }

    // MARK: - Line Profile

    /// Where the bars of the CMC-7 line start, as a straight line across the image.
    struct LinePlacement: Hashable {
        /// The row of the top of the bars at the middle column.
        var top: Double
        /// The rows the top goes down by from the first column to the last.
        var tilt: Double
    }

    /// Finds the CMC-7 line without telling ink from paper.
    ///
    /// The line is where a window as tall as its bars holds the most contrast between neighbouring columns. It is found
    /// across the whole image, then near there in each sixteenth of it, and a straight line through those places
    /// follows a slight skew.
    ///
    /// - Parameter barHeight: The height of a bar, in pixels.
    /// - Returns: The line, or `nil` when the image cannot hold one.
    func linePlacement(barHeight: Int) -> LinePlacement? {
        let segments = 16
        guard barHeight > 0, height >= barHeight, width >= 2 * segments else { return nil }

        let contrasts = (0..<segments).map { segment in
            let columns = segment * width / segments..<(segment + 1) * width / segments
            return (0..<height).map { rowContrast(y: $0, columns: columns) }
        }
        let total = (0..<height).map { row in contrasts.reduce(0) { $0 + $1[row] } }
        let lowestTop = height - barHeight
        let line = Self.highestWindow(of: barHeight, in: total, startingIn: 0...lowestTop).start
        let nearby = max(0, line - barHeight / 2)...min(lowestTop, line + barHeight / 2)
        // Segments without bars have little contrast, and squaring it leaves them next to no say.
        let points = contrasts.enumerated().map { segment, contrast in
            let window = Self.highestWindow(of: barHeight, in: contrast, startingIn: nearby)
            return (
                x: (Double(segment) + 0.5) * Double(width) / Double(segments), top: Double(window.start),
                weight: Double(window.sum) * Double(window.sum)
            )
        }
        let weight = points.reduce(0) { $0 + $1.weight }
        guard weight > 0 else { return nil }
        let meanX = points.reduce(0) { $0 + $1.x * $1.weight } / weight
        let meanTop = points.reduce(0) { $0 + $1.top * $1.weight } / weight
        let spread = points.reduce(0) { $0 + ($1.x - meanX) * ($1.x - meanX) * $1.weight }
        // With contrast in a single segment there is no straight line to follow.
        guard spread > 0 else { return nil }
        let slope = points.reduce(0) { $0 + ($1.x - meanX) * ($1.top - meanTop) * $1.weight } / spread

        return LinePlacement(top: meanTop + slope * (Double(width) / 2 - meanX), tilt: slope * Double(width))
    }

    /// The darkness of each column along horizontal slices of the CMC-7 line, from 0 (white) to 255 (black).
    ///
    /// - Parameters:
    ///   - placement: Where the line is.
    ///   - barHeight: The height of a bar, in pixels, and at least `sliceCount`.
    ///   - sliceCount: The number of slices the bars are cut into.
    /// - Returns: The slices from the top, with one value per column.
    func lineProfiles(at placement: LinePlacement, barHeight: Int, sliceCount: Int) -> [[Float]] {
        pixels.withUnsafeBufferPointer { pixels in
            (0..<sliceCount).map { slice in
                let rows = slice * barHeight / sliceCount..<(slice + 1) * barHeight / sliceCount
                return (0..<width).map { x in
                    let top = Int((placement.top + placement.tilt * (Double(x) / Double(width) - 0.5)).rounded())
                    var sum = 0
                    for row in rows {
                        sum += Int(pixels[min(max(top + row, 0), height - 1) * width + x])
                    }
                    return 255 - Float(sum) / Float(rows.count)
                }
            }
        }
    }

    /// The run of `length` values with the highest sum, among those starting in `starts`.
    private static func highestWindow(
        of length: Int, in values: [Int], startingIn starts: ClosedRange<Int>
    ) -> (start: Int, sum: Int) {
        var sum = values[starts.lowerBound..<starts.lowerBound + length].reduce(0, +)
        var highest = (start: starts.lowerBound, sum: sum)
        for start in starts.dropFirst() {
            sum += values[start + length - 1] - values[start - 1]
            if sum > highest.sum { highest = (start, sum) }
        }
        return highest
    }

    /// The sum of the differences between neighbouring columns of a row.
    private func rowContrast(y: Int, columns: Range<Int>) -> Int {
        pixels.withUnsafeBufferPointer { pixels in
            var sum = 0
            for x in columns.dropFirst() {
                sum += abs(Int(pixels[y * width + x]) - Int(pixels[y * width + x - 1]))
            }
            return sum
        }
    }

    private func isInk(x: Int, y: Int) -> Bool {
        pixels[y * width + x] < 100
    }
}
