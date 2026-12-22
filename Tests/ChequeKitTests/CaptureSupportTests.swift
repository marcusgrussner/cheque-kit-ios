import CoreMedia
import Testing

@testable import ChequeKit

struct CaptureSupportTests {
    @Test(
        "Reads frames at least 3840 by 2160, either way up",
        arguments: [
            (3840, 2160, true), (2160, 3840, true), (4032, 3024, true), (1920, 1080, false), (3840, 1600, false),
        ]
    )
    func readsLargeEnoughFrames(width: Int32, height: Int32, readable: Bool) {
        // GIVEN
        let dimensions = CMVideoDimensions(width: width, height: height)

        // WHEN
        let isReadable = CaptureSupport.isReadable(dimensions)

        // THEN
        #expect(isReadable == readable)
    }

    @Test("Picks the smallest frame size it can read")
    func picksSmallestReadableSize() throws {
        // GIVEN
        let sizes = [
            CMVideoDimensions(width: 4032, height: 3024), CMVideoDimensions(width: 1920, height: 1080),
            CMVideoDimensions(width: 3840, height: 2160),
        ]

        // WHEN
        let picked = try #require(CaptureSupport.smallestReadable(among: sizes))

        // THEN
        #expect(picked.width == 3840)
        #expect(picked.height == 2160)
    }

    @Test("Picks nothing from a camera without a frame size it can read")
    func picksNothingWithoutReadableSize() {
        // GIVEN
        let sizes = [CMVideoDimensions(width: 1280, height: 720), CMVideoDimensions(width: 1920, height: 1080)]

        // WHEN
        let picked = CaptureSupport.smallestReadable(among: sizes)

        // THEN
        #expect(picked == nil)
    }

    @Test(
        "Limits the exposure to 1/250 s, or to the nearest one the format allows",
        arguments: [
            (CMTime(value: 1, timescale: 50_000), CMTime(value: 1, timescale: 3), CMTime(value: 1, timescale: 250)),
            (CMTime(value: 1, timescale: 100), CMTime(value: 1, timescale: 3), CMTime(value: 1, timescale: 100)),
            (CMTime(value: 1, timescale: 50_000), CMTime(value: 1, timescale: 500), CMTime(value: 1, timescale: 500)),
        ]
    )
    func limitsExposure(shortest: CMTime, longest: CMTime, expected: CMTime) {
        // GIVEN a format's shortest and longest exposures

        // WHEN
        let limit = CaptureSupport.exposureLimit(shortest: shortest, longest: longest)

        // THEN
        #expect(CMTimeCompare(limit, expected) == 0)
    }

    @Test("Picks nothing from a camera without formats")
    func picksNothingWithoutFormats() {
        // GIVEN
        let sizes: [CMVideoDimensions] = []

        // WHEN
        let picked = CaptureSupport.smallestReadable(among: sizes)

        // THEN
        #expect(picked == nil)
    }
}
