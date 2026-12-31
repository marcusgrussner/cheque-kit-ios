import CoreGraphics
import Testing

@_spi(Experimental) @testable import ChequeKit

struct FrontScannerTests {
    /// The width of the photo, which tells it apart from the frames.
    private static let photoWidth = 100

    /// The width of the cheque read in a photo, which tells it apart from the photo itself.
    private static func chequeWidth(inPhoto width: Int) -> Int { width / 2 + 1 }

    @Test("Returns the cheque read in the photo that gives the reading the frames agreed on")
    func returnsChequeOfMatchingPhoto() async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()
        await scan.agree(on: specimen)

        // WHEN
        await scan.takePhoto(reading: .success(specimen))

        // THEN
        let result = try await scan.task.value
        #expect(result.image.width == Self.chequeWidth(inPhoto: Self.photoWidth))
        #expect(result.reading == specimen)
        #expect(scan.source.isStopped)
    }

    @Test("Keeps the source running while it takes and reads the photo")
    func keepsSourceRunningDuringPhoto() async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()
        await scan.agree(on: specimen)

        // WHEN
        await scan.source.waitUntilPhotoRequested()
        let isStoppedForPhoto = scan.source.isStopped
        scan.source.finishPhoto(with: .success(SteppedFrameReading.frame(Self.photoWidth)))
        _ = await scan.started.next()
        let isStoppedForReading = scan.source.isStopped
        scan.reading.finish(with: .success(specimen))
        _ = try await scan.task.value

        // THEN
        #expect(!isStoppedForPhoto)
        #expect(!isStoppedForReading)
        #expect(scan.source.isStopped)
    }

    @Test("Goes back to the frames when the photo shows another cheque, and returns the next one that matches")
    func startsOverAfterOtherReading() async throws {
        // GIVEN
        var scan = await Scan.started()
        let other = try Self.otherVerified()
        await scan.agree(on: try Self.specimen())
        await scan.takePhoto(reading: .success(other))

        // WHEN
        await scan.agree(on: other)
        await scan.takePhoto(reading: .success(other))

        // THEN
        #expect(try await scan.task.value.reading == other)
    }

    @Test("Goes back to the frames when the photo cannot be read")
    func startsOverAfterUnreadablePhoto() async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()
        await scan.agree(on: specimen)
        await scan.takePhoto(reading: .failure(ChequeReader.ReadError.lineNotFound))

        // WHEN
        await scan.agree(on: specimen)
        await scan.takePhoto(reading: .success(specimen))

        // THEN
        #expect(try await scan.task.value.reading == specimen)
    }

    @Test("Goes back to the frames when the photo cannot be taken")
    func startsOverAfterFailedPhoto() async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()
        await scan.agree(on: specimen)
        await scan.failPhoto()

        // WHEN
        await scan.agree(on: specimen)
        await scan.takePhoto(reading: .success(specimen))

        // THEN
        #expect(try await scan.task.value.reading == specimen)
    }

    @Test("Gives up and stops the source once it has rejected as many photos as the limit")
    func givesUpAtPhotoLimit() async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()

        // WHEN
        for _ in 1...PhotoScan.photoLimit {
            await scan.agree(on: specimen)
            await scan.failPhoto()
        }

        // THEN
        await #expect(throws: PhotoScan.ScanError.photosRejected) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    @Test("Ends the scan and stops the source when the source fails")
    func throwsWhenSourceFails() async {
        // GIVEN
        let scan = await Scan.started()

        // WHEN
        scan.source.fail(with: SourceFailure())

        // THEN
        await #expect(throws: PhotoScan.ScanError.sourceFailed) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    @Test("Ends the scan when the source fails while it takes the photo")
    func throwsWhenSourceFailsDuringPhoto() async throws {
        // GIVEN
        var scan = await Scan.started()
        await scan.agree(on: try Self.specimen())
        await scan.source.waitUntilPhotoRequested()

        // WHEN
        scan.source.fail(with: SourceFailure())
        scan.source.finishPhoto(with: .failure(PhotoFailure()))

        // THEN
        await #expect(throws: PhotoScan.ScanError.sourceFailed) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    @Test("Reports the source that fails while it takes the last photo, rather than the photo")
    func throwsWhenSourceFailsDuringLastPhoto() async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()
        for _ in 1..<PhotoScan.photoLimit {
            await scan.agree(on: specimen)
            await scan.failPhoto()
        }
        await scan.agree(on: specimen)
        await scan.source.waitUntilPhotoRequested()

        // WHEN
        scan.source.fail(with: SourceFailure())
        scan.source.finishPhoto(with: .failure(PhotoFailure()))

        // THEN
        await #expect(throws: PhotoScan.ScanError.sourceFailed) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    @Test("Throws a cancellation error and stops the source when cancelled before the frames agree")
    func throwsWhenCancelledBeforeAgreement() async {
        // GIVEN
        let scan = await Scan.started()

        // WHEN
        scan.task.cancel()

        // THEN
        await #expect(throws: CancellationError.self) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    @Test("Returns no photo when cancelled while it takes one")
    func throwsWhenCancelledDuringPhoto() async throws {
        // GIVEN
        var scan = await Scan.started()
        await scan.agree(on: try Self.specimen())
        await scan.source.waitUntilPhotoRequested()

        // WHEN
        scan.task.cancel()
        scan.source.finishPhoto(with: .success(SteppedFrameReading.frame(Self.photoWidth)))

        // THEN
        await #expect(throws: CancellationError.self) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    @Test("Returns no photo when cancelled while it reads one that matches")
    func throwsWhenCancelledDuringPhotoReading() async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()
        await scan.agree(on: specimen)
        await scan.source.waitUntilPhotoRequested()
        scan.source.finishPhoto(with: .success(SteppedFrameReading.frame(Self.photoWidth)))
        _ = await scan.started.next()

        // WHEN
        scan.task.cancel()
        scan.reading.finish(with: .success(specimen))

        // THEN
        await #expect(throws: CancellationError.self) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    @Test("Does not read a frame with an issue, and starts the agreement over")
    func holdsBackOnFrameWithIssue() async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()
        scan.source.send(SteppedFrameReading.frame(1))
        var framesRead = [await scan.started.next()]
        scan.reading.finish(with: .success(specimen))

        // WHEN
        scan.source.send(SteppedFrameReading.frame(SteppedView.darkWidth))
        await scan.view.waitUntilDarkSeen()
        for number in 2...3 {
            scan.source.send(SteppedFrameReading.frame(number))
            framesRead.append(await scan.started.next())
            scan.reading.finish(with: .success(specimen))
        }
        await scan.takePhoto(reading: .success(specimen))

        // THEN
        #expect(framesRead == [1, 2, 3])
        #expect(try await scan.task.value.reading == specimen)
    }

    @Test(
        "Goes back to the frames when the photo has an issue",
        arguments: [SteppedView.darkWidth, SteppedView.softWidth])
    func startsOverAfterPhotoWithIssue(photoWidth: Int) async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()
        await scan.agree(on: specimen)

        // WHEN
        await scan.source.waitUntilPhotoRequested()
        scan.source.finishPhoto(with: .success(SteppedFrameReading.frame(photoWidth)))
        await scan.agree(on: specimen)
        await scan.takePhoto(reading: .success(specimen))

        // THEN
        #expect(try await scan.task.value.image.width == Self.chequeWidth(inPhoto: Self.photoWidth))
    }

    @Test("Reads a frame softer than a photo may be")
    func readsSoftFrame() async throws {
        // GIVEN
        var scan = await Scan.started()
        let specimen = try Self.specimen()

        // WHEN
        scan.source.send(SteppedFrameReading.frame(SteppedView.softWidth))

        // THEN
        #expect(await scan.started.next() == SteppedView.softWidth)
        scan.reading.finish(with: .success(specimen))
        scan.task.cancel()
        await #expect(throws: CancellationError.self) { try await scan.task.value }
    }

    @Test("Reports the issues of its frames")
    func reportsIssues() async throws {
        // GIVEN
        let specimen = try Self.specimen()
        let reports = Reports()
        var scan = await Scan.started(reportingIssues: { await reports.add($0) })

        // WHEN
        for time in [0, 1] {
            scan.source.send(SteppedFrameReading.frame(SteppedView.darkWidth), at: Double(time))
            await scan.view.waitUntilDarkSeen()
        }
        await scan.agree(on: specimen)
        await scan.takePhoto(reading: .success(specimen))

        // THEN
        _ = try await scan.task.value
        #expect(await reports.all == [[.tooDark]])
    }

    // MARK: - Scan

    /// A scan in progress, whose frames, photos and reads the test drives.
    private struct Scan {
        let source: ManualFrameSource
        let reading: SteppedFrameReading
        let view: SteppedView
        let task: Task<ChequeReader.ReadCheque, any Error>
        var started: AsyncStream<Int>.Iterator

        /// Starts a scan and waits until it has started its source.
        static func started(
            reportingIssues report: @escaping @Sendable (Set<QualityIssue>) async -> Void = { _ in }
        ) async -> Scan {
            let source = ManualFrameSource()
            let reading = SteppedFrameReading()
            let view = SteppedView()
            let scanner = FrontScanner(
                view: view.view,
                read: { image in
                    let cheque = SteppedFrameReading.frame(FrontScannerTests.chequeWidth(inPhoto: image.width))
                    return ChequeReader.ReadCheque(image: cheque, reading: try await reading.read(image))
                })
            let task = Task { try await scanner.scan(from: source, reportingIssues: report) }
            await source.waitUntilStarted()
            return Scan(
                source: source, reading: reading, view: view, task: task,
                started: reading.startedFrames.makeAsyncIterator())
        }

        /// Sends two frames that both give `agreed`.
        mutating func agree(on agreed: CMC7Reading) async {
            for number in 1...2 {
                source.send(SteppedFrameReading.frame(number))
                _ = await started.next()
                reading.finish(with: .success(agreed))
            }
        }

        /// Gives the scan the photo it asks for, and ends the reading of that photo with `outcome`.
        mutating func takePhoto(reading outcome: Result<CMC7Reading, any Error>) async {
            await source.waitUntilPhotoRequested()
            source.finishPhoto(with: .success(SteppedFrameReading.frame(FrontScannerTests.photoWidth)))
            _ = await started.next()
            reading.finish(with: outcome)
        }

        /// Fails the photo the scan asks for.
        func failPhoto() async {
            await source.waitUntilPhotoRequested()
            source.finishPhoto(with: .failure(PhotoFailure()))
        }
    }

    private struct PhotoFailure: Error {}
    private struct SourceFailure: Error {}

    private static func specimen() throws -> CMC7Reading {
        CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine))
    }

    /// A verified reading of another line: the specimen with its cheque number and second check digit changed.
    private static func otherVerified() throws -> CMC7Reading {
        let reading = CMC7Reading(line: try CMC7Line(parsing: "001123400180001245200001234566"))
        try #require(reading.isVerified)
        return reading
    }
}
