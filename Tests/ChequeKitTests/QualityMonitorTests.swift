import CoreGraphics
import Testing

@_spi(Experimental) @testable import ChequeKit

struct QualityMonitorTests {
    @Test("Reports an issue once it has lasted, and only once")
    func reportsLastingIssue() async {
        #expect(await Self.reports(of: [.none]) == [])
        #expect(await Self.reports(of: [.none, .none, .none]) == [[.chequeNotFound]])
        #expect(await Self.reports(of: [.none, .none, .none], every: 0.1) == [])
        #expect(await Self.reports(of: [.none, .none, .none, .none, .none], every: 0.1) == [[.chequeNotFound]])
    }

    @Test("Ignores a single frame that misses the cheque")
    func ignoresSingleMiss() async {
        #expect(await Self.reports(of: [.good, .none, .good, .good]) == [])
        #expect(await Self.reports(of: [.none, .none, .good, .none]) == [[.chequeNotFound]])
    }

    @Test("Reports that the issues are gone once that has lasted")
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

    @Test("Does not count the time before an interruption")
    func startsOverAfterInterruption() async {
        #expect(await Self.reports(of: [.none, .none], interruptions: [0, 1]) == [])
        #expect(await Self.reports(of: [.none, .none, .none], interruptions: [0, 1, 1]) == [[.chequeNotFound]])
    }

    @Test("Does not take a corner placed a few pixels away in the next frame for movement")
    func ignoresJitter() async {
        let sights = (0..<30).map { $0.isMultiple(of: 2) ? Sight.good : .shifted }
        #expect(await Self.reports(of: sights, every: 1.0 / 30) == [])
    }

    @Test("Finds a frame good enough to read unless it has an issue that holds the scan back")
    func tellsWhatToRead() async {
        #expect(await Self.verdicts(of: [.good, .far, .none, .failure, .good]) == [true, false, false, false, true])
    }

    @Test("Holds the scan back while the cheque moves, unless movement only guides")
    func holdsBackOnMovement() async {
        let sights: [Sight] = [.good, .away, .good, .away]
        #expect(await Self.verdicts(of: sights) == [true, false, false, false])
        #expect(await Self.verdicts(of: sights, guidingOnly: [.moving]) == [true, true, true, true])
        #expect(await Self.reports(of: sights) == [[.moving]])
    }

    // MARK: - Monitor

    /// What a frame shows.
    private enum Sight {
        case none, good, shifted, away, far, farAndDark, failure

        func view(at time: Double) throws -> ChequeView? {
            switch self {
            case .none: nil
            case .good: .make(left: 100, time: time)
            case .shifted: .make(left: 120, time: time)
            case .away: .make(left: 300, time: time)
            case .far: .make(width: 1000, time: time)
            case .farAndDark: .make(width: 1000, brightness: 40, time: time)
            case .failure: throw Failure()
            }
        }
    }

    private struct Failure: Error {}

    /// The reports of a monitor that checks one frame for each of `sights`, `interval` seconds apart.
    private static func reports(
        of sights: [Sight], every interval: Double = 0.4, interruptions: [Int]? = nil
    ) async -> [Set<QualityIssue>] {
        await check(sights, every: interval, interruptions: interruptions).reports
    }

    /// Whether a monitor finds each of `sights` good enough to read.
    private static func verdicts(of sights: [Sight], guidingOnly: Set<QualityIssue> = []) async -> [Bool] {
        await check(sights, every: 0.4, guidingOnly: guidingOnly).verdicts
    }

    private static func check(
        _ sights: [Sight], every interval: Double, interruptions: [Int]? = nil, guidingOnly: Set<QualityIssue> = []
    ) async -> (reports: [Set<QualityIssue>], verdicts: [Bool]) {
        let reports = Reports()
        // The width of a frame tells which sight it shows.
        let monitor = QualityMonitor(
            guidingOnly: guidingOnly, edgeWidth: 5,
            view: { try sights[$0.image.width - 1].view(at: $0.time) }, report: { await reports.add($0) })
        var verdicts: [Bool] = []
        for index in sights.indices {
            verdicts.append(
                await monitor.check(
                    SourceFrame(
                        image: SteppedFrameReading.frame(index + 1), interruptions: interruptions?[index] ?? 0,
                        time: Double(index) * interval)))
        }
        return (await reports.all, verdicts)
    }
}
