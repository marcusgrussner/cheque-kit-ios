import Testing

@testable import ChequeKit

struct FrameReaderTests {
    @Test("Returns the reading that two consecutive frames agree on")
    func returnsAgreedReading() async throws {
        // GIVEN
        let (source, reading, scan) = Self.startScan()
        var started = reading.startedFrames.makeAsyncIterator()
        let specimen = try Self.specimen()
        await source.waitUntilStarted()

        // WHEN
        source.send(SteppedFrameReading.frame(1))
        _ = await started.next()
        reading.finish(with: .success(specimen))
        source.send(SteppedFrameReading.frame(2))
        _ = await started.next()
        reading.finish(with: .success(specimen))

        // THEN
        #expect(try await scan.value == specimen)
    }

    @Test("Drops the frames that arrive while it reads, keeping only the latest")
    func dropsFramesWhileBusy() async throws {
        // GIVEN
        let (source, reading, scan) = Self.startScan()
        var started = reading.startedFrames.makeAsyncIterator()
        let specimen = try Self.specimen()
        await source.waitUntilStarted()
        source.send(SteppedFrameReading.frame(1))
        let first = await started.next()

        // WHEN
        source.send(SteppedFrameReading.frame(2))
        source.send(SteppedFrameReading.frame(3))
        reading.finish(with: .success(specimen))
        let second = await started.next()
        reading.finish(with: .success(specimen))

        // THEN
        #expect(first == 1)
        #expect(second == 3)
        #expect(try await scan.value == specimen)
    }

    @Test("Counts a frame it fails to read as a frame without a line")
    func startsOverAfterFailedFrame() async throws {
        // GIVEN
        let (source, reading, scan) = Self.startScan()
        var started = reading.startedFrames.makeAsyncIterator()
        let specimen = try Self.specimen()
        await source.waitUntilStarted()

        // WHEN
        let outcomes: [Result<CMC7Reading, any Error>] = [
            .success(specimen), .failure(ChequeReader.ReadError.lineNotFound), .success(specimen),
        ]
        for (index, outcome) in outcomes.enumerated() {
            source.send(SteppedFrameReading.frame(index + 1))
            _ = await started.next()
            reading.finish(with: outcome)
        }
        scan.cancel()

        // THEN
        #expect(try await scan.value == nil)
    }

    @Test("Starts over after an interruption, even when the frames around it agree")
    func startsOverAfterInterruption() async throws {
        // GIVEN
        let (source, reading, scan) = Self.startScan()
        var started = reading.startedFrames.makeAsyncIterator()
        let specimen = try Self.specimen()
        await source.waitUntilStarted()
        source.send(SteppedFrameReading.frame(1))
        _ = await started.next()
        reading.finish(with: .success(specimen))

        // WHEN
        source.interrupt()
        var framesRead: [Int?] = []
        for number in 2...3 {
            source.send(SteppedFrameReading.frame(number))
            framesRead.append(await started.next())
            reading.finish(with: .success(specimen))
        }

        // THEN
        #expect(framesRead == [2, 3])
        #expect(try await scan.value == specimen)
    }

    @Test("Throws the error that ends the frames")
    func throwsErrorOfFrames() async throws {
        // GIVEN
        let (source, _, scan) = Self.startScan()
        await source.waitUntilStarted()

        // WHEN
        source.fail(with: SourceFailure())

        // THEN
        await #expect(throws: SourceFailure.self) { try await scan.value }
    }

    @Test("Returns nothing when the scan is cancelled")
    func returnsNothingWhenCancelled() async throws {
        // GIVEN
        let (source, _, scan) = Self.startScan()
        await source.waitUntilStarted()

        // WHEN
        scan.cancel()
        let result = try await scan.value

        // THEN
        #expect(result == nil)
    }

    @Test("Returns nothing when the scan is cancelled while it reads the frame that would agree")
    func returnsNothingWhenCancelledDuringRead() async throws {
        // GIVEN
        let (source, reading, scan) = Self.startScan()
        var started = reading.startedFrames.makeAsyncIterator()
        let specimen = try Self.specimen()
        await source.waitUntilStarted()
        source.send(SteppedFrameReading.frame(1))
        _ = await started.next()
        reading.finish(with: .success(specimen))
        source.send(SteppedFrameReading.frame(2))
        _ = await started.next()

        // WHEN
        scan.cancel()
        reading.finish(with: .success(specimen))

        // THEN
        #expect(try await scan.value == nil)
    }

    // MARK: - Scan

    /// Starts reading frames from a source the test drives, with reads the test finishes.
    private static func startScan() -> (ManualFrameSource, SteppedFrameReading, Task<CMC7Reading?, any Error>) {
        let source = ManualFrameSource()
        let reading = SteppedFrameReading()
        let reader = FrameReader(read: reading.read)
        let (frames, continuation) = AsyncThrowingStream.makeStream(
            of: SourceFrame.self, bufferingPolicy: .bufferingNewest(1))
        source.start(
            delivering: { continuation.yield($0) },
            failing: { continuation.finish(throwing: $0) })
        let scan = Task { try await reader.agreedReading(in: frames) }
        return (source, reading, scan)
    }

    private struct SourceFailure: Error {}

    private static func specimen() throws -> CMC7Reading {
        CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine))
    }
}
