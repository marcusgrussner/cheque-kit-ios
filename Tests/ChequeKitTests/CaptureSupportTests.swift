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

    /// Widths and heights of the photos a format allows, with the width to ask for.
    private static let photoSizeCases: [(sizes: [[Int32]], width: Int32)] = [
        ([[3840, 2160], [4032, 2268]], 4032),
        ([[3840, 2160], [4032, 3024], [8064, 6048]], 4032),
        ([[8064, 6048], [5712, 4284]], 5712),
        ([[3840, 2160]], 3840),
    ]

    @Test("Asks for the largest photo within the limit, or the smallest when all are larger", arguments: photoSizeCases)
    func picksPhotoSize(sizes: [[Int32]], width: Int32) {
        // GIVEN
        let dimensions = sizes.map { CMVideoDimensions(width: $0[0], height: $0[1]) }

        // WHEN
        let picked = CaptureSupport.photoSize(among: dimensions)

        // THEN
        #expect(picked?.width == width)
    }

    @Test("Picks no photo size from a format without any")
    func picksNoPhotoSizeWithoutSizes() {
        // WHEN / THEN
        #expect(CaptureSupport.photoSize(among: []) == nil)
    }

    @Test("Picks the format with the largest photo, then the one with the better processing")
    func picksFormatWithBestPhoto() {
        // GIVEN
        let same = CaptureSupport.FormatTraits(photo: Self.frame)
        let larger = CaptureSupport.FormatTraits(photo: Self.largerPhoto)
        let largerAndBetter = CaptureSupport.FormatTraits(photo: Self.largerPhoto, hasHighPhotoQuality: true)

        // WHEN
        let picked = CaptureSupport.bestFormat(among: [same, larger, largerAndBetter])

        // THEN
        #expect(picked == 2)
    }

    @Test("Prefers a format that films fast enough in 8 bits over one with a larger photo")
    func prefersFormatThatSuitsFrames() {
        // GIVEN
        let slow = CaptureSupport.FormatTraits(isFastEnough: false, photo: Self.largerPhoto)
        let tenBit = CaptureSupport.FormatTraits(isEightBit: false, photo: Self.largerPhoto)
        let plain = CaptureSupport.FormatTraits(photo: Self.frame)

        // WHEN
        let picked = CaptureSupport.bestFormat(among: [slow, tenBit, plain])

        // THEN
        #expect(picked == 2)
    }

    @Test("Picks the first of the formats that are as good, and none from an empty list")
    func picksFirstOfEqualFormats() {
        // GIVEN
        let format = CaptureSupport.FormatTraits(photo: Self.frame)

        // WHEN / THEN
        #expect(CaptureSupport.bestFormat(among: [format, format]) == 0)
        #expect(CaptureSupport.bestFormat(among: []) == nil)
    }

    private static let frame = CMVideoDimensions(width: 3840, height: 2160)
    private static let largerPhoto = CMVideoDimensions(width: 4032, height: 2268)
}
