import Testing

@testable import ChequeKit

struct CMC7LineMatcherTests {
    private typealias Match = CMC7LineMatcher.Match

    @Test("Draws every character of the font with ten rows of seven bars")
    func drawsEveryCharacter() {
        // GIVEN
        let glyphs = CMC7LineMatcher.glyphs

        // THEN
        #expect(Set(glyphs.keys) == Set(CMC7Decoder.characterByPattern.values))
        for glyph in glyphs.values {
            #expect(glyph.split(separator: " ").map(\.count) == Array(repeating: 7, count: 10))
        }
    }

    @Test("Trusts a clear match that neighbouring scales repeat")
    func trustsRepeatedMatch() throws {
        // GIVEN
        let match = Match(digits: Fixtures.specimenLine, score: 0.8, margin: 0.1)

        // WHEN
        let reading = CMC7LineMatcher.agreedLine(among: [nil, match, match, match, nil])

        // THEN
        #expect(reading?.line == (try CMC7Line(parsing: Fixtures.specimenLine)))
    }

    @Test("Rejects a match that too few neighbouring scales repeat")
    func rejectsUnrepeatedMatch() {
        // GIVEN
        let match = Match(digits: Fixtures.specimenLine, score: 0.8, margin: 0.1)

        // THEN
        #expect(CMC7LineMatcher.agreedLine(among: [match, match, nil, match]) == nil)
    }

    @Test("Rejects a match with a digit that is nearly a tie")
    func rejectsNearTie() {
        // GIVEN
        let match = Match(digits: Fixtures.specimenLine, score: 0.8, margin: 0.01)

        // THEN
        #expect(CMC7LineMatcher.agreedLine(among: [match, match, match]) == nil)
    }

    @Test("Rejects a repeated line when another one matches better")
    func rejectsOutmatchedLine() {
        // GIVEN
        let match = Match(digits: Fixtures.specimenLine, score: 0.7, margin: 0.1)
        let better = Match(
            digits: Fixtures.specimenLine.replacing(position: 1, with: "9"), score: 0.8, margin: 0.1)

        // THEN
        #expect(CMC7LineMatcher.agreedLine(among: [match, match, match, better]) == nil)
    }

    @Test("Rejects a line whose check digit does not match")
    func rejectsUnverifiedLine() {
        // GIVEN
        let match = Match(
            digits: Fixtures.specimenLine.replacing(position: 30, with: "0"), score: 0.8, margin: 0.1)

        // THEN
        #expect(CMC7LineMatcher.agreedLine(among: [match, match, match]) == nil)
    }

    @Test("Trusts nothing on blank paper or on too short a profile", arguments: [0, 20, 3_000])
    func trustsNothingWithoutLine(width: Int) {
        // GIVEN
        let profiles = Array(
            repeating: [Float](repeating: 60, count: width), count: CMC7LineMatcher.sliceCount)

        // WHEN
        let matches = CMC7LineMatcher.matches(in: profiles, pixelsPerMillimetre: 17)

        // THEN
        #expect(CMC7LineMatcher.agreedLine(among: matches) == nil)
    }

    @Test(
        "Finds the line from a placement slightly off it",
        arguments: [(0.0, 0.0), (0.4, 0.0), (-0.4, 0.0), (0.2, 1.6), (-0.2, -1.6)])
    func movesToLine(top: Double, tilt: Double) throws {
        // GIVEN
        let strip = GreyImage(ChequeReader.lineStrip(of: SyntheticSpecimen.make(brokenBars: true)))
        let found = try #require(strip.linePlacement(barHeight: Int(CMC7LineMatcher.barHeight * 18)))
        let start = GreyImage.LinePlacement(top: found.top + top * 18, tilt: found.tilt + tilt * 18)

        // WHEN
        let reading = CMC7LineMatcher.reading(in: strip, startingAt: start, pixelsPerMillimetre: 18)

        // THEN
        #expect(reading?.line == (try CMC7Line(parsing: Fixtures.specimenLine)))
    }
}
