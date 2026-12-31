import CoreGraphics
import Foundation
import Testing

@_spi(Experimental) @testable import ChequeKit

struct BackScannerTests {
    @Test("Returns the back cropped from the photo once the cheque was still for long enough")
    func returnsBack() async throws {
        // GIVEN
        let scan = await Scan.started()

        // WHEN
        await scan.show(.back, at: [0, 0.3, 0.6])
        await scan.takePhoto(.back)

        // THEN
        #expect(try await scan.task.value.width == Scan.cropWidth)
        #expect(scan.source.isStopped)
    }

    @Test("Waits for the cheque to be turned over, and says so")
    func waitsForTurnedCheque() async throws {
        // GIVEN
        let reports = Reports()
        let scan = await Scan.started(reportingIssues: { await reports.add($0) })

        // WHEN
        await scan.show(.front, at: [0, 1, 2])
        await scan.show(.back, at: [3, 4])
        await scan.takePhoto(.back)

        // THEN
        _ = try await scan.task.value
        #expect(await reports.all == [[.notTurnedOver], []])
    }

    // A photo taken too early would leave the frames after it unseen, and the test would never end.
    @Test("Starts waiting again after a frame with an issue", arguments: [Sight.dark, .front, .none, .away, .blurred])
    func startsOverAfterIssue(sight: Sight) async throws {
        // GIVEN
        let scan = await Scan.started()
        await scan.show(.back, at: [0, 0.3])

        // WHEN
        await scan.show(sight, at: [0.45])
        // Late enough for the cheque that was away to have come back slowly.
        await scan.show(.back, at: [3, 3.4, 3.6])
        await scan.takePhoto(.back)

        // THEN
        #expect(try await scan.task.value.width == Scan.cropWidth)
    }

    @Test("Starts waiting again after an interruption")
    func startsOverAfterInterruption() async throws {
        // GIVEN
        let scan = await Scan.started()
        await scan.show(.back, at: [0, 0.3])

        // WHEN
        scan.source.interrupt()
        await scan.show(.back, at: [5, 5.4, 5.6])
        await scan.takePhoto(.back)

        // THEN
        #expect(try await scan.task.value.width == Scan.cropWidth)
    }

    @Test("Goes back to the frames when the photo has an issue", arguments: [Sight.dark, .front, .none, .soft])
    func startsOverAfterRejectedPhoto(sight: Sight) async throws {
        // GIVEN
        let scan = await Scan.started()
        await scan.show(.back, at: [0, 1])
        await scan.takePhoto(sight)

        // WHEN
        await scan.show(.back, at: [2, 3])
        await scan.takePhoto(.back)

        // THEN
        #expect(try await scan.task.value.width == Scan.cropWidth)
    }

    @Test("Gives up once it has rejected as many photos as the limit")
    func givesUpAtPhotoLimit() async {
        // GIVEN
        let scan = await Scan.started()

        // WHEN
        for number in 0..<PhotoScan.photoLimit {
            await scan.show(.back, at: [Double(number * 2), Double(number * 2 + 1)])
            await scan.takePhoto(.front)
        }

        // THEN
        await #expect(throws: PhotoScan.ScanError.photosRejected) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    @Test("Ends the scan when the source fails")
    func throwsWhenSourceFails() async {
        // GIVEN
        let scan = await Scan.started()

        // WHEN
        scan.source.fail(with: Failure())

        // THEN
        await #expect(throws: PhotoScan.ScanError.sourceFailed) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    @Test("Throws a cancellation error when cancelled while it waits")
    func throwsWhenCancelled() async {
        // GIVEN
        let scan = await Scan.started()
        await scan.show(.back, at: [0])

        // WHEN
        scan.task.cancel()

        // THEN
        await #expect(throws: CancellationError.self) { try await scan.task.value }
        #expect(scan.source.isStopped)
    }

    // MARK: - Scan

    private struct Failure: Error {}

    /// What a frame or photo shows. The width of the image tells it.
    enum Sight: Int {
        case back = 1
        case away, front, dark, none, blurred
        /// Sharp enough for a frame, but not for a photo.
        case soft

        func view(at time: TimeInterval) -> ChequeView? {
            switch self {
            case .back: return .make(left: 100, time: time)
            case .away: return .make(left: 300, time: time)
            case .front:
                var view = ChequeView.make(left: 100, time: time)
                view.showsFront = true
                return view
            case .dark: return .make(left: 100, brightness: 40, time: time)
            case .none: return nil
            case .blurred: return .make(left: 100, edgeWidth: 7, time: time)
            case .soft: return .make(left: 100, edgeWidth: 6.3, time: time)
            }
        }
    }

    /// A scan in progress, whose frames and photos the test drives.
    private struct Scan {
        static let cropWidth = 50

        let source: ManualFrameSource
        let task: Task<CGImage, any Error>
        private let looks: AsyncStream<Void>

        static func started(
            reportingIssues report: @escaping @Sendable (Set<QualityIssue>) async -> Void = { _ in }
        ) async -> Scan {
            let source = ManualFrameSource()
            let (looks, continuation) = AsyncStream.makeStream(of: Void.self)
            let scanner = BackScanner(
                view: { frame, _ in
                    continuation.yield()
                    return Sight(rawValue: frame.image.width)?.view(at: frame.time)
                },
                crop: { _ in SteppedFrameReading.frame(cropWidth) })
            let task = Task {
                try await scanner.scan(from: source, after: SteppedFrameReading.frame(1), reportingIssues: report)
            }
            await source.waitUntilStarted()
            return Scan(source: source, task: task, looks: looks)
        }

        /// Sends a frame at each of `times`, each once the one before it was looked at.
        func show(_ sight: Sight, at times: [TimeInterval]) async {
            for time in times {
                source.send(SteppedFrameReading.frame(sight.rawValue), at: time)
                await waitForLook()
            }
        }

        /// Gives the scan the photo it asks for.
        func takePhoto(_ sight: Sight) async {
            await source.waitUntilPhotoRequested()
            source.finishPhoto(with: .success(SteppedFrameReading.frame(sight.rawValue)))
            await waitForLook()
        }

        private func waitForLook() async {
            var iterator = looks.makeAsyncIterator()
            await iterator.next()
        }
    }
}
