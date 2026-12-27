#if os(iOS)
    import AVFoundation
    import CoreGraphics
    import Testing

    @_spi(Experimental) @testable import ChequeKit

    struct ChequeScannerTests {
        @Test("Returns the front of the cheque in the photo")
        func returnsFront() async throws {
            // GIVEN
            let (source, reads, scanner) = try Self.make()
            let scan = Task { try await scanner.scanFront() }
            await source.waitUntilStarted()

            // WHEN
            await Self.agree(source, reads)
            await source.waitUntilPhotoRequested()
            source.finishPhoto(with: .success(SteppedFrameReading.frame(100)))

            // THEN
            let front = try await scan.value
            #expect(front.image.width == 100)
            #expect(front.reading.isVerified)
        }

        @Test("Passes the quality issues of the frames on")
        func reportsIssues() async throws {
            // GIVEN
            let view = SteppedView()
            let (source, reads, scanner) = try Self.make(view: view)
            let reports = Reports()
            let scan = Task { try await scanner.scanFront { await reports.add($0) } }
            await source.waitUntilStarted()

            // WHEN
            for time in [0, 1] {
                source.send(SteppedFrameReading.frame(SteppedView.darkWidth), at: Double(time))
                await view.waitUntilDarkSeen()
            }
            await Self.agree(source, reads)
            await source.waitUntilPhotoRequested()
            source.finishPhoto(with: .success(SteppedFrameReading.frame(100)))

            // THEN
            _ = try await scan.value
            #expect(await reports.all == [[.tooDark]])
        }

        @Test("Returns the back of the cheque in the photo")
        func returnsBack() async throws {
            // GIVEN
            let view = SteppedView()
            let source = ManualFrameSource()
            let scanner = ChequeScanner(
                source: source, session: AVCaptureSession(), scanner: FrontScanner(),
                backScanner: BackScanner(view: { frame, _ in view.view(frame) }, crop: { $0 }))
            let front = ChequeScanner.FrontScan(
                image: SteppedFrameReading.frame(1),
                reading: CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine)))
            let scan = Task { try await scanner.scanBack(after: front) }
            await source.waitUntilStarted()

            // WHEN
            for time in [0, 1] {
                source.send(SteppedFrameReading.frame(1), at: Double(time))
                await view.waitUntilSeen()
            }
            await source.waitUntilPhotoRequested()
            source.finishPhoto(with: .success(SteppedFrameReading.frame(100)))

            // THEN
            #expect(try await scan.value.image.width == 100)
        }

        @Test("Refuses a second scan while one is in progress, which goes on")
        func refusesSecondScan() async throws {
            // GIVEN
            let (source, _, scanner) = try Self.make()
            let scan = Task { try await scanner.scanFront() }
            await source.waitUntilStarted()

            // WHEN / THEN
            await #expect(throws: ChequeScanner.ScanError.alreadyScanning) { try await scanner.scanFront() }
            #expect(!source.isStopped)
            scan.cancel()
            await #expect(throws: CancellationError.self) { try await scan.value }
        }

        @Test("Reports a camera that fails, and can scan again afterwards")
        func scansAgainAfterFailure() async throws {
            // GIVEN
            let (source, _, scanner) = try Self.make()
            let failed = Task { try await scanner.scanFront() }
            await source.waitUntilStarted()

            // WHEN
            source.fail(with: AVError(.mediaServicesWereReset))

            // THEN
            await #expect(throws: ChequeScanner.ScanError.cameraFailed) { try await failed.value }
            let next = Task { try await scanner.scanFront() }
            await source.waitUntilStarted()
            next.cancel()
            await #expect(throws: CancellationError.self) { try await next.value }
        }

        @Test("Reports photos that do not match the frames")
        func reportsRejectedPhotos() async throws {
            // GIVEN
            let (source, reads, scanner) = try Self.make()
            let scan = Task { try await scanner.scanFront() }
            await source.waitUntilStarted()

            // WHEN
            for _ in 1...PhotoScan.photoLimit {
                await Self.agree(source, reads)
                await source.waitUntilPhotoRequested()
                source.finishPhoto(with: .failure(AVError(.unknown)))
            }

            // THEN
            await #expect(throws: ChequeScanner.ScanError.photosRejected) { try await scan.value }
        }

        #if targetEnvironment(simulator)
            @Test("Is unsupported on the simulator, which has no camera")
            func isUnsupportedOnSimulator() {
                #expect(!ChequeScanner.isSupported)
                #expect(throws: ChequeScanner.SetupError.cameraUnavailable) { try ChequeScanner() }
            }
        #endif

        // MARK: - Scanner

        /// A scanner over a source the test drives, whose images all give the same verified reading.
        ///
        /// - Returns: The source, a signal for each image as the scanner starts reading it, and the scanner.
        private static func make(
            view: SteppedView = SteppedView()
        ) throws -> (ManualFrameSource, AsyncStream<Void>, ChequeScanner) {
            let source = ManualFrameSource()
            let (reads, continuation) = AsyncStream.makeStream(of: Void.self)
            let specimen = CMC7Reading(line: try CMC7Line(parsing: Fixtures.specimenLine))
            let scanner = FrontScanner(
                view: view.view,
                read: { image in
                    continuation.yield()
                    return ChequeReader.ReadCheque(image: image, reading: specimen)
                })
            return (source, reads, ChequeScanner(source: source, session: AVCaptureSession(), scanner: scanner))
        }

        /// Sends two frames, the second once the first is being read, so that it does not replace it.
        private static func agree(_ source: ManualFrameSource, _ reads: AsyncStream<Void>) async {
            var iterator = reads.makeAsyncIterator()
            for number in 1...2 {
                source.send(SteppedFrameReading.frame(number))
                await iterator.next()
            }
        }
    }
#endif
