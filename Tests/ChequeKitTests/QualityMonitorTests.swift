import CoreGraphics
import Testing

@_spi(Experimental) @testable import ChequeKit

struct QualityMonitorTests {
    @Test("Reports an issue once two frames in a row have it, and only once")
    func reportsAfterTwoFrames() async {
        #expect(await Self.reports(of: [.none]) == [])
        #expect(await Self.reports(of: [.none, .none, .none]) == [[.chequeNotFound]])
    }

    @Test("Ignores a single frame that misses the cheque")
    func ignoresSingleMiss() async {
        #expect(await Self.reports(of: [.good, .none, .good, .good]) == [])
        #expect(await Self.reports(of: [.none, .none, .good, .none]) == [[.chequeNotFound]])
    }

    @Test("Reports that the issues are gone once two frames in a row have none")
    func reportsEndOfIssues() async {
        #expect(await Self.reports(of: [.far, .far, .good, .good]) == [[.tooFar], []])
    }

    @Test("Reports an issue that stays while another comes and goes")
    func reportsIssuesOnTheirOwn() async {
        #expect(await Self.reports(of: [.far, .farAndDark, .far, .farAndDark]) == [[.tooFar]])
    }

    @Test("Skips a frame that cannot be processed")
    func skipsFailedFrame() async {
        #expect(await Self.reports(of: [.none, .failure, .none]) == [[.chequeNotFound]])
    }

    @Test("Does not count the frames around an interruption as two in a row")
    func startsOverAfterInterruption() async {
        #expect(await Self.reports(of: [.none, .none], interruptions: [0, 1]) == [])
        #expect(await Self.reports(of: [.none, .none, .none], interruptions: [0, 1, 1]) == [[.chequeNotFound]])
    }

    // MARK: - Monitor

    /// What a frame shows.
    private enum Sight {
        case none, good, far, farAndDark, failure

        func view() throws -> ChequeView? {
            switch self {
            case .none: nil
            case .good: .make()
            case .far: .make(width: 1000)
            case .farAndDark: .make(width: 1000, brightness: 40)
            case .failure: throw Failure()
            }
        }
    }

    private struct Failure: Error {}

    /// The reports of a monitor that checks one frame for each of `sights`.
    private static func reports(of sights: [Sight], interruptions: [Int]? = nil) async -> [Set<QualityIssue>] {
        let reports = Reports()
        // The time of a frame tells which sight it shows.
        let monitor = QualityMonitor(
            view: { try sights[Int($0.time)].view() }, report: { await reports.add($0) })
        for index in sights.indices {
            await monitor.check(
                SourceFrame(
                    image: SteppedFrameReading.frame(1), interruptions: interruptions?[index] ?? 0,
                    time: Double(index)))
        }
        return await reports.all
    }
}
