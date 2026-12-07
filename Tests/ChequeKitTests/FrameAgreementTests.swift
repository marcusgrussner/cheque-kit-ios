import Testing

@testable import ChequeKit

struct FrameAgreementTests {
    @Test("Accepts a verified reading that the next frame repeats")
    func acceptsRepeatedReading() throws {
        // GIVEN
        var agreement = FrameAgreement()
        let reading = try Self.specimen()

        // WHEN
        let first = agreement.record(reading)
        let second = agreement.record(reading)

        // THEN
        #expect(first == nil)
        #expect(second == reading)
    }

    @Test("Accepts nothing from a single frame")
    func acceptsNothingFromSingleFrame() throws {
        // GIVEN
        var agreement = FrameAgreement()

        // WHEN
        let accepted = agreement.record(try Self.specimen())

        // THEN
        #expect(accepted == nil)
    }

    @Test("Accepts nothing from two different verified readings")
    func acceptsNothingFromDifferentReadings() throws {
        // GIVEN
        var agreement = FrameAgreement()

        // WHEN
        let first = agreement.record(try Self.specimen())
        let second = agreement.record(try Self.otherVerified())

        // THEN
        #expect(first == nil)
        #expect(second == nil)
    }

    @Test("Accepts the later reading once it repeats after a different one")
    func acceptsLaterRepeatedReading() throws {
        // GIVEN
        var agreement = FrameAgreement()
        let later = try Self.otherVerified()
        _ = agreement.record(try Self.specimen())

        // WHEN
        let first = agreement.record(later)
        let second = agreement.record(later)

        // THEN
        #expect(first == nil)
        #expect(second == later)
    }

    @Test("Starts over when a frame between two equal readings reads no line")
    func startsOverAfterFrameWithoutLine() throws {
        // GIVEN
        var agreement = FrameAgreement()
        let reading = try Self.specimen()
        _ = agreement.record(reading)

        // WHEN
        let missing = agreement.record(nil)
        let after = agreement.record(reading)

        // THEN
        #expect(missing == nil)
        #expect(after == nil)
    }

    @Test("Starts over when a frame between two equal readings is unverified")
    func startsOverAfterUnverifiedFrame() throws {
        // GIVEN
        var agreement = FrameAgreement()
        let reading = try Self.specimen()
        _ = agreement.record(reading)

        // WHEN
        let unverified = agreement.record(try Self.unverified())
        let after = agreement.record(reading)

        // THEN
        #expect(unverified == nil)
        #expect(after == nil)
    }

    @Test("Never accepts unverified readings, even when they repeat")
    func neverAcceptsUnverifiedReadings() throws {
        // GIVEN
        var agreement = FrameAgreement()
        let unverified = try Self.unverified()

        // WHEN
        let first = agreement.record(unverified)
        let second = agreement.record(unverified)

        // THEN
        #expect(first == nil)
        #expect(second == nil)
    }

    @Test("Needs two new frames after accepting a reading")
    func startsOverAfterAccepting() throws {
        // GIVEN
        var agreement = FrameAgreement()
        let reading = try Self.specimen()
        _ = agreement.record(reading)
        _ = agreement.record(reading)

        // WHEN
        let third = agreement.record(reading)
        let fourth = agreement.record(reading)

        // THEN
        #expect(third == nil)
        #expect(fourth == reading)
    }

    // MARK: - Readings

    private static func specimen() throws -> CMC7Reading {
        CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine))
    }

    /// A verified reading of another line: the specimen with its cheque number and second check digit changed.
    private static func otherVerified() throws -> CMC7Reading {
        let reading = CMC7Reading(line: try CMC7Line(parsing: "001123400180001245200001234566"))
        try #require(reading.isVerified)
        return reading
    }

    /// The specimen with its last check digit misread.
    private static func unverified() throws -> CMC7Reading {
        let reading = CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine.replacing(position: 30, with: "0")))
        try #require(!reading.isVerified)
        return reading
    }
}
