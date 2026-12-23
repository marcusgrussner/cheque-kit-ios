import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Testing

@_spi(Experimental) @testable import ChequeKit

struct ChequeReaderTests {
    @Test("Reads the CMC-7 line of a specimen photographed in perspective")
    func readsSpecimen() async throws {
        // GIVEN
        let photo = SyntheticSpecimen.photo(
            of: SyntheticSpecimen.make(), at: Self.perspective, size: CGSize(width: 3840, height: 2400))

        // WHEN
        let reading = try await ChequeReader().read(photo)

        // THEN
        #expect(reading.isVerified)
        #expect(reading.line == (try CMC7Line(parsing: Fixtures.specimenLine)))
    }

    @Test("Returns the cheque it read, cropped and straightened, with its reading")
    func returnsStraightenedCheque() async throws {
        // GIVEN
        let photo = SyntheticSpecimen.photo(
            of: SyntheticSpecimen.make(), at: Self.perspective, size: CGSize(width: 3840, height: 2400))

        // WHEN
        let cheque = try await ChequeReader().readCheque(in: photo)

        // THEN
        let aspectRatio = CGFloat(cheque.image.width) / CGFloat(cheque.image.height)
        #expect(cheque.image.width < photo.width)
        #expect(abs(aspectRatio - ChequeSize.aspectRatio) < 0.01)
        #expect(cheque.reading.line == (try CMC7Line(parsing: Fixtures.specimenLine)))
        // The image alone still reads, so it holds the whole cheque.
        #expect(try await ChequeReader().read(cheque.image) == cheque.reading)
    }

    @Test("Reads the CMC-7 line of a specimen photographed in dim or bright light", arguments: [-2.0, 1.0, 1.5])
    func readsSpecimenInDimOrBrightLight(stops: Double) async throws {
        // GIVEN
        let photo = SyntheticSpecimen.photo(
            of: SyntheticSpecimen.make(), at: Self.perspective, size: CGSize(width: 3840, height: 2400))

        // WHEN
        let reading = try await ChequeReader().read(Self.exposed(photo, by: stops))

        // THEN
        #expect(reading.isVerified)
        #expect(reading.line == (try CMC7Line(parsing: Fixtures.specimenLine)))
    }

    @Test("Returns an unverified reading without correcting it")
    func returnsUnverifiedReading() async throws {
        // GIVEN
        let misprinted = Fixtures.specimenLine.replacing(position: 30, with: "0")
        let photo = SyntheticSpecimen.photo(
            of: SyntheticSpecimen.make(digits: misprinted), at: Self.perspective,
            size: CGSize(width: 3840, height: 2400))

        // WHEN
        let reading = try await ChequeReader().read(photo)

        // THEN
        #expect(reading.mismatchedGroups == [.third])
        #expect(reading.line == (try CMC7Line(parsing: misprinted)))
    }

    @Test("Reads a line so blurred that its bars cannot be told apart")
    func readsBlurredSpecimen() async throws {
        // GIVEN
        let photo = Self.blurred(
            SyntheticSpecimen.photo(
                of: SyntheticSpecimen.make(brokenBars: true), at: Self.perspective,
                size: CGSize(width: 3840, height: 2400)))

        // WHEN
        let reading = try await ChequeReader().read(photo)

        // THEN
        #expect(reading.isVerified)
        #expect(reading.line == (try CMC7Line(parsing: Fixtures.specimenLine)))
    }

    @Test("Does not correct a blurred line whose check digit is wrong")
    func rejectsBlurredMisprint() async throws {
        // GIVEN
        let misprinted = Fixtures.specimenLine.replacing(position: 30, with: "0")
        let photo = Self.blurred(
            SyntheticSpecimen.photo(
                of: SyntheticSpecimen.make(digits: misprinted, brokenBars: true), at: Self.perspective,
                size: CGSize(width: 3840, height: 2400)))

        // WHEN / THEN
        await #expect(throws: ChequeReader.ReadError.lineNotFound) {
            try await ChequeReader().read(photo)
        }
    }

    @Test("Finds no cheque in an empty photo")
    func findsNoCheque() async {
        // WHEN / THEN
        await #expect(throws: ChequeReader.ReadError.chequeNotFound) {
            try await ChequeReader().read(SyntheticPhoto.make(cheque: nil))
        }
    }

    @Test("Finds no line on a cheque without one")
    func findsNoLine() async {
        // GIVEN
        let photo = SyntheticPhoto.make(
            cheque: ChequeCorners(
                topLeft: CGPoint(x: 300, y: 1000), topRight: CGPoint(x: 1700, y: 1000),
                bottomRight: CGPoint(x: 1700, y: 400), bottomLeft: CGPoint(x: 300, y: 400)))

        // WHEN / THEN
        await #expect(throws: ChequeReader.ReadError.lineNotFound) {
            try await ChequeReader().read(photo)
        }
    }

    @Test("Keeps the whole CMC-7 line in the grey strip it rotates")
    func keepsLineInStrip() throws {
        // GIVEN
        let specimen = SyntheticSpecimen.make()

        // WHEN
        let strip = ChequeReader.lineStrip(of: specimen)

        // THEN
        #expect(strip.width == specimen.width)
        #expect(strip.height == specimen.height - specimen.height * 3 / 4)
        #expect(strip.colorSpace?.model == .monochrome)
        let image = GreyImage(strip)
        let band = try #require(image.bandRows())
        let digits = CMC7Decoder.text(bars: image.bars(in: band)).filter { $0.isASCII && $0.isNumber }
        #expect(digits == Fixtures.specimenLine)
    }

    @Test("Accepts a verified reading that a neighbouring angle confirms")
    func acceptsConfirmedReading() throws {
        // GIVEN
        let verified = CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine))
        let readings = [0: verified, 1: verified]

        // WHEN
        let reading = ChequeReader.agreedReading { readings[$0] }

        // THEN
        #expect(reading == verified)
    }

    @Test("Ignores a verified reading that no neighbouring angle confirms")
    func ignoresUnconfirmedReading() throws {
        // GIVEN
        let lucky = CMC7Reading(line: try CMC7Line(parsing: "001123400180001245200001234566"))
        let verified = CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine))
        let readings = [0: lucky, 5: verified, -5: verified, 6: verified]

        // WHEN
        let reading = ChequeReader.agreedReading { readings[$0] }

        // THEN
        #expect(reading == verified)
    }

    @Test("Falls back to the first unverified reading")
    func fallsBackToUnverifiedReading() throws {
        // GIVEN
        let misprinted = Fixtures.specimenLine.replacing(position: 30, with: "0")
        let unverified = CMC7Reading(line: try CMC7Line(parsing: misprinted))
        let lucky = CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine))
        let readings = [2: unverified, 7: lucky]

        // WHEN
        let reading = ChequeReader.agreedReading { readings[$0] }

        // THEN
        #expect(reading == unverified)
    }

    /// Returns `photo` darkened or lightened by `stops`, as a camera exposing for too little or too much light would.
    private static func exposed(_ photo: CGImage, by stops: Double) -> CGImage {
        let filter = CIFilter.exposureAdjust()
        filter.inputImage = CIImage(cgImage: photo)
        filter.ev = Float(stops)
        return CIContext().createCGImage(filter.outputImage!, from: filter.outputImage!.extent)!
    }

    /// Returns `photo` as a camera out of focus would take it.
    private static func blurred(_ photo: CGImage) -> CGImage {
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = CIImage(cgImage: photo).clampedToExtent()
        filter.radius = 4
        return CIContext().createCGImage(
            filter.outputImage!, from: CGRect(x: 0, y: 0, width: photo.width, height: photo.height))!
    }

    private static let perspective = ChequeCorners(
        topLeft: CGPoint(x: 360, y: 1900), topRight: CGPoint(x: 3480, y: 1960),
        bottomRight: CGPoint(x: 3640, y: 520), bottomLeft: CGPoint(x: 200, y: 600))
}
