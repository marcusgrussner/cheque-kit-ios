import Testing

@_spi(Experimental) @testable import ChequeKit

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
        #expect(await scan.value == specimen)
    }

    @Test("Stops the source once it accepts a reading")
    func stopsSourceAfterAccepting() async throws {
        // GIVEN
        let (source, reading, scan) = Self.startScan()
        var started = reading.startedFrames.makeAsyncIterator()
        let specimen = try Self.specimen()
        await source.waitUntilStarted()

        // WHEN
        for number in 1...2 {
            source.send(SteppedFrameReading.frame(number))
            _ = await started.next()
            reading.finish(with: .success(specimen))
        }
        _ = await scan.value

        // THEN
        #expect(source.isStopped)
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
        #expect(await scan.value == specimen)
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
        #expect(await scan.value == nil)
    }

    @Test("Returns nothing and stops the source when the scan is cancelled")
    func stopsSourceWhenCancelled() async throws {
        // GIVEN
        let (source, _, scan) = Self.startScan()
        await source.waitUntilStarted()

        // WHEN
        scan.cancel()
        let result = await scan.value

        // THEN
        #expect(result == nil)
        #expect(source.isStopped)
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
        #expect(await scan.value == nil)
        #expect(source.isStopped)
    }

    // MARK: - Scan

    /// Starts reading frames from a source the test drives, with reads the test finishes.
    private static func startScan() -> (ManualFrameSource, SteppedFrameReading, Task<CMC7Reading?, Never>) {
        let source = ManualFrameSource()
        let reading = SteppedFrameReading()
        let reader = FrameReader(read: reading.read)
        let scan = Task { await reader.agreedReading(from: source) }
        return (source, reading, scan)
    }

    private static func specimen() throws -> CMC7Reading {
        CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine))
    }
}
