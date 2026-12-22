import Accelerate
import Foundation

/// Reads a CMC-7 line too blurred for its bars to be told apart, by matching whole characters.
///
/// Blur merges the bars of a character, but each of the 13 characters still leaves its own pattern of dark and light.
/// The matcher compares the darkness along the line with every character drawn at several amounts of blur, since a
/// lens does not blur the whole line alike, and finds the 34 characters that together match best in the fixed layout
/// of a line: `<`, 8 digits, `<`, 10 digits, `>`, 12 digits and `:`.
///
/// The layout makes the matcher always give 30 digits, even where there is no line, so one match proves little:
/// ``CMC7LineMatcher/agreedLine(among:)`` decides which can be trusted.
enum CMC7LineMatcher {
    /// The line that matched best at one scale.
    struct Match: Hashable {
        /// The 30 digits, group after group.
        let digits: String
        /// The mean correlation of the line's characters, up to 1.
        let score: Float
        /// The smallest lead of a digit's correlation over that of the next best digit.
        let margin: Float
    }

    /// The resolution at which characters are matched, in pixels per millimetre.
    private static let density = 12.0

    /// The scales tried, relative to the font's usual size: the detected corners do not give the cheque's size exactly.
    static let scales = stride(from: 0.94, through: 1.1, by: 0.02).map { $0 }

    /// Matches the line at each of ``scales``, with `nil` where the profiles are too short to hold one.
    ///
    /// - Parameters:
    ///   - profiles: The darkness of each column along each slice of the line, from the top.
    ///   - pixelsPerMillimetre: The columns in a millimetre of cheque.
    /// - Returns: The best match at each scale, in the order of ``scales``.
    static func matches(in profiles: [[Float]], pixelsPerMillimetre: Double) -> [Match?] {
        scales.map { match(in: profiles, pixelsPerMillimetre: pixelsPerMillimetre, scale: $0) }
    }

    private static func match(in profiles: [[Float]], pixelsPerMillimetre: Double, scale: Double) -> Match? {
        match(in: profiles.map { resampled($0, step: pixelsPerMillimetre * scale / density) })
    }

    // MARK: - Placement

    // The steps, in millimetres, by which the line is moved and tilted to see whether it matches better there.
    private static let topStep = 0.2
    private static let tiltStep = 0.8

    /// The most steps taken from where the line was found.
    private static let mostSteps = 6

    /// Reads the line in `strip`, if it can be trusted.
    ///
    /// A line placed slightly off its bars can match wrong characters, and match the same ones at every scale. So the
    /// placement moves to wherever the line matches better, and counts only once no placement beside it does.
    ///
    /// - Parameters:
    ///   - strip: The part of a straightened cheque that holds the line.
    ///   - pixelsPerMillimetre: The pixels in a millimetre of cheque.
    /// - Returns: A verified reading, or `nil` when there is none to be trusted.
    static func reading(in strip: GreyImage, pixelsPerMillimetre: Double) -> CMC7Reading? {
        strip.linePlacement(barHeight: Int(barHeight * pixelsPerMillimetre)).flatMap {
            reading(in: strip, startingAt: $0, pixelsPerMillimetre: pixelsPerMillimetre)
        }
    }

    /// Reads the line in `strip` near `start`, if it can be trusted.
    static func reading(
        in strip: GreyImage, startingAt start: GreyImage.LinePlacement, pixelsPerMillimetre: Double
    ) -> CMC7Reading? {
        let barHeight = Int(barHeight * pixelsPerMillimetre)
        guard barHeight >= sliceCount else { return nil }
        var placement = start
        func profiles(at placement: GreyImage.LinePlacement) -> [[Float]] {
            strip.lineProfiles(at: placement, barHeight: barHeight, sliceCount: sliceCount)
        }

        for _ in 0...mostSteps {
            let matches = matches(in: profiles(at: placement), pixelsPerMillimetre: pixelsPerMillimetre)
            guard let best = bestIndex(among: matches), let score = matches[best]?.score else { return nil }
            let better = [(topStep, 0), (-topStep, 0), (0, tiltStep), (0, -tiltStep)]
                .map { top, tilt in
                    GreyImage.LinePlacement(
                        top: placement.top + top * pixelsPerMillimetre,
                        tilt: placement.tilt + tilt * pixelsPerMillimetre)
                }
                .map { beside in
                    let match = match(
                        in: profiles(at: beside), pixelsPerMillimetre: pixelsPerMillimetre, scale: scales[best])
                    return (placement: beside, score: match?.score ?? 0)
                }
                .filter { $0.score > score }
                .max { $0.score < $1.score }
            guard let better else { return agreedLine(among: matches) }
            placement = better.placement
        }
        return nil
    }

    // MARK: - Agreement

    /// The fewest neighbouring scales that must match the same line.
    private static let agreeingScales = 3

    /// The smallest lead every digit must have over the next best one.
    private static let smallestMargin: Float = 0.03

    /// The line among `matches` that can be trusted, if any.
    ///
    /// A match always has 30 digits, and one wrong line in a thousand passes the three check digits by chance. So a
    /// line counts only when it is the best match of all, passes its check digits, repeats at neighbouring scales and
    /// has no digit that is nearly a tie. No digit is ever changed to make the check digits pass.
    ///
    /// - Parameter matches: The matches at each of ``scales``, in order.
    /// - Returns: The verified reading of that line, or `nil` when none can be trusted.
    static func agreedLine(among matches: [Match?]) -> CMC7Reading? {
        guard let best = bestIndex(among: matches), let match = matches[best],
            match.margin >= smallestMargin, let line = try? CMC7Line(parsing: match.digits)
        else { return nil }
        let agreeing =
            1 + matches[..<best].reversed().prefix { $0?.digits == match.digits }.count
            + matches[(best + 1)...].prefix { $0?.digits == match.digits }.count
        let reading = CMC7Reading(line: line)
        return agreeing >= agreeingScales && reading.isVerified ? reading : nil
    }

    private static func bestIndex(among matches: [Match?]) -> Int? {
        matches.indices.filter { matches[$0] != nil }.max { matches[$0]!.score < matches[$1]!.score }
    }

    // MARK: - Font

    // In millimetres, measured between bar centres on real cheques.
    private static let shortInterval = 0.325
    private static let longInterval = 0.545
    private static let margin = 0.45
    private static let characterPitch = 3.5
    private static let groupPitch = 5.45

    /// The height of a character, in millimetres.
    static let barHeight = 3.1

    /// The horizontal slices of the line matched together, from the top.
    static let sliceCount = 5

    /// Where each character has ink: ten rows from the top, each with the seven bars from the left.
    ///
    /// The bars of the CMC-7 font are broken so that people can read the character too, and the breaks help tell apart
    /// characters whose intervals blur has merged. Measured on real cheques.
    static let glyphs: [Character: String] = [
        "0": ".#####. ####### ####### ##...## ##...## ##...## ##...## ####### ####### .#####.",
        "1": ".####.. #####.. ##.##.. #..##.. ...##.. ...#### ####### ####### ####### #######",
        "2": ".#####. ####### ##...## .....## ....### ..###.. .##.... ###.... ####### #######",
        "3": ".#####. ####### ####.## .....## ...#### ...#### .....## ###..## ####### .#####.",
        "4": "...#### ..##### .####.. ####... ##..... ##..... ####### ####### ##..### ....###",
        "5": "####### ####### ##..... ##..... ######. ####### .....## .....## ####### ######.",
        "6": ".#####. ####### ##..... ##..... ######. ####### ##...## ##...## ####### .#####.",
        "7": "####### ####### ####### #...### #...### ....### ...#### ..####. ..###.. .####..",
        "8": ".#####. ####### ##...## ##...## ..####. ..###.. ##...## ##...## ###.### .##.##.",
        "9": ".#####. ####### ##...## ##...## ####### .###### .....## .....## ####### .#####.",
        ":": "...#### .###### ####### ####### ####### ####### ####### ####### ######. ####...",
        "<": "####### ####### ####### ####### ####### ####### ....... ....... ####### #######",
        ">": "..####. .#####. ####### ####### ####### .#####. .#####. .#####. ###..## ##...##",
    ]

    private static let windowWidth = Int((4 * shortInterval + 2 * longInterval + 2 * margin) * density)

    /// Each character at each amount of blur, slice by slice, with zero mean and unit length over all its slices.
    private static let templates: [(character: Character, slices: [[Float]])] =
        CMC7Decoder.characterByPattern.sorted { $0.key < $1.key }.flatMap { pattern, character in
            [0.07, 0.1, 0.13, 0.16, 0.2, 0.24].map { (character, template(character, pattern: pattern, blur: $0)) }
        }

    private static func template(_ character: Character, pattern: String, blur: Double) -> [[Float]] {
        var bars = [margin]
        for interval in pattern {
            bars.append(bars[bars.count - 1] + (interval == "S" ? shortInterval : longInterval))
        }
        let rows = glyphs[character]!.split(separator: " ").map { $0.map { $0 == "#" ? 1.0 : 0 } }
        let rowHeight = barHeight / Double(rows.count)

        let slices = (0..<sliceCount).map { slice -> [Double] in
            // The ink of each bar in this slice, with the rows around it blurred in.
            let centre = (Double(slice) + 0.5) * barHeight / Double(sliceCount)
            let spread = (blur * blur + rowHeight * rowHeight / 4).squareRoot()
            let weights = (-3..<rows.count + 3).map { row in
                gaussian((Double(row) + 0.5) * rowHeight - centre, spread: spread)
            }
            let total = weights.reduce(0, +)
            let inks = bars.indices.map { bar in
                rows.indices.reduce(0) { $0 + rows[$1][bar] * weights[$1 + 3] } / total
            }
            return (0..<windowWidth).map { x in
                zip(bars, inks).reduce(0) { $0 + $1.1 * gaussian(Double(x) / density - $1.0, spread: blur) }
            }
        }
        let count = Double(windowWidth * sliceCount)
        let mean = slices.joined().reduce(0, +) / count
        let length = slices.joined().reduce(0) { $0 + ($1 - mean) * ($1 - mean) }.squareRoot()
        return slices.map { $0.map { Float(($0 - mean) / length) } }
    }

    private static func gaussian(_ distance: Double, spread: Double) -> Double {
        exp(-distance * distance / (2 * spread * spread))
    }

    // MARK: - Layout

    private static let layout = Array("<dddddddd<dddddddddd>dddddddddddd:")

    /// How far the character at `index` of the layout starts from the one before it, in pixels.
    private static func pitches(before index: Int) -> ClosedRange<Int> {
        let startsGroup = index > 1 && !layout[index - 1].isLetter
        let longest = startsGroup ? groupPitch * 1.05 : characterPitch * 1.07
        return Int(characterPitch * 0.93 * density)...Int(longest * density)
    }

    // MARK: - Matching

    private static func match(in profiles: [[Float]]) -> Match? {
        let correlations = correlations(in: profiles)
        guard let count = correlations["0"]?.count, count > 0 else { return nil }
        let digits = "0123456789".map { ($0, correlations[$0]!) }
        let bestDigit = digits.dropFirst().reduce(digits[0].1) { vDSP.maximum($0, $1.1) }

        // totals[i][x] is the best sum of correlations of the characters up to i, with i starting at x.
        var totals: [[Float]] = []
        for (index, character) in layout.enumerated() {
            let own = character.isLetter ? bestDigit : correlations[character]!
            guard let previous = totals.last else {
                totals.append(own)
                continue
            }
            totals.append(vDSP.add(own, bestReach(of: previous, pitches: pitches(before: index))))
        }

        let last = vDSP.indexOfMaximum(totals[totals.count - 1])
        guard last.1 > 0 else { return nil }
        var x = Int(last.0)
        var read: [Character] = []
        var smallestMargin = Float.infinity
        for index in layout.indices.reversed() {
            if layout[index].isLetter {
                let ranked = digits.map { ($0.0, $0.1[x]) }.sorted { $0.1 > $1.1 }
                read.append(ranked[0].0)
                smallestMargin = min(smallestMargin, ranked[0].1 - ranked[1].1)
            }
            guard index > 0 else { break }
            let pitches = pitches(before: index)
            let candidates = max(0, x - pitches.upperBound)...(x - pitches.lowerBound)
            x = candidates.max { totals[index - 1][$0] < totals[index - 1][$1] }!
        }
        return Match(
            digits: String(read.reversed()), score: last.1 / Float(layout.count), margin: smallestMargin)
    }

    /// For each start of a character, the best of `totals` among the starts of the character before it.
    private static func bestReach(of totals: [Float], pitches: ClosedRange<Int>) -> [Float] {
        let unreachable: Float = -1_000
        let padded = [Float](repeating: unreachable, count: pitches.upperBound) + totals
        var best = [Float](repeating: unreachable, count: totals.count)
        vDSP_vswmax(padded, 1, &best, 1, vDSP_Length(totals.count), vDSP_Length(pitches.count))
        return best
    }

    /// The correlation of each character with the profiles, at each column it can start at and its best blur.
    private static func correlations(in profiles: [[Float]]) -> [Character: [Float]] {
        guard let width = profiles.first?.count, width >= windowWidth else { return [:] }
        func summed(_ slices: [[Float]]) -> [Float] { slices.dropFirst().reduce(slices[0]) { vDSP.add($0, $1) } }
        let ones = [Float](repeating: 1, count: windowWidth)
        let sums = vDSP.correlate(summed(profiles), withKernel: ones)
        let squares = vDSP.correlate(summed(profiles.map { vDSP.square($0) }), withKernel: ones)
        // The floor keeps noise on blank paper from matching as well as print does.
        let count = Float(windowWidth * sliceCount)
        let floor = 2 * count.squareRoot()
        let contrasts = zip(sums, squares).map { sum, square in
            max(0, square - sum * sum / count).squareRoot() + floor
        }
        var best: [Character: [Float]] = [:]
        for template in templates {
            let products = zip(profiles, template.slices).map { vDSP.correlate($0, withKernel: $1) }
            let own = vDSP.divide(summed(products), contrasts)
            best[template.character] = best[template.character].map { vDSP.maximum($0, own) } ?? own
        }
        return best
    }

    /// Reads `profile` every `step` columns, between columns by linear interpolation.
    private static func resampled(_ profile: [Float], step: Double) -> [Float] {
        let count = Int(Double(profile.count - 1) / step)
        return (0..<max(0, count)).map { index in
            let position = Double(index) * step
            let left = Int(position)
            let fraction = Float(position - Double(left))
            return profile[left] * (1 - fraction) + profile[left + 1] * fraction
        }
    }
}
