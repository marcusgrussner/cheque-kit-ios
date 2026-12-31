import CoreGraphics
import Foundation

/// Checks the frames of a scan for quality issues, and reports the issues each time they change.
///
/// A single frame can miss a cheque that the frames around it show, so an issue is reported, or reported as gone, only
/// once every frame for ``settlingTime`` says so. Otherwise the guidance the user sees would flicker.
actor QualityMonitor {
    /// How long a change must last before it is reported, in seconds.
    static let settlingTime: TimeInterval = 0.3

    /// The shortest time over which movement is measured, in seconds. Over less, the detector placing a corner a few
    /// pixels away would look like a fast movement.
    static let movementTime: TimeInterval = 0.1

    private let guidingOnly: Set<QualityIssue>
    private let largestEdgeWidth: CGFloat
    /// Finds the cheque in a frame, if there is one.
    private let view: @Sendable (SourceFrame) throws -> ChequeView?
    private let report: @Sendable (Set<QualityIssue>) async -> Void

    private var interruptions: Int?
    /// The cheque that movement is measured from.
    private var reference: ChequeView?
    private var isMoving = false
    private var reported: Set<QualityIssue> = []
    /// Since when each issue has differed from what was reported.
    private var changes: [QualityIssue: TimeInterval] = [:]

    /// Creates a monitor.
    ///
    /// - Parameters:
    ///   - guidingOnly: The issues that are reported but do not hold the scan back.
    ///   - largestEdgeWidth: The widest the edges of the cheque may be in a frame.
    ///   - view: Finds the cheque in a frame.
    ///   - report: Receives the issues each time they change, starting from none. The next frame waits for it.
    init(
        guidingOnly: Set<QualityIssue> = [],
        edgeWidth largestEdgeWidth: CGFloat,
        view: @escaping @Sendable (SourceFrame) throws -> ChequeView?,
        report: @escaping @Sendable (Set<QualityIssue>) async -> Void
    ) {
        self.guidingOnly = guidingOnly
        self.largestEdgeWidth = largestEdgeWidth
        self.view = view
        self.report = report
    }

    /// Checks the next frame, and reports the issues if they changed.
    ///
    /// - Returns: Whether the frame is good enough to go on with: it could be processed and none of its own issues holds the
    ///   scan back, whatever was reported.
    func check(_ frame: SourceFrame) async -> Bool {
        let found: ChequeView?
        do {
            found = try view(frame)
        } catch {
            return false
        }
        if frame.interruptions != interruptions {
            // Nothing is known about the time in between.
            interruptions = frame.interruptions
            reference = nil
            changes = [:]
        }
        let issues = issues(of: found)
        let settled = settle(issues, at: frame.time)
        if settled != reported {
            reported = settled
            await report(settled)
        }
        return issues.isSubset(of: guidingOnly)
    }

    /// The issues of a frame, with its movement measured over at least ``movementTime``.
    private func issues(of found: ChequeView?) -> Set<QualityIssue> {
        guard let found, let reference else {
            self.reference = found
            isMoving = false
            return ChequeView.issues(of: found, after: nil, edgeWidth: largestEdgeWidth)
        }
        guard found.time - reference.time >= Self.movementTime else {
            let issues = ChequeView.issues(of: found, after: nil, edgeWidth: largestEdgeWidth)
            return isMoving ? issues.union([.moving]) : issues
        }
        let issues = ChequeView.issues(of: found, after: reference, edgeWidth: largestEdgeWidth)
        self.reference = found
        isMoving = issues.contains(.moving)
        return issues
    }

    /// What was reported, with the changes that have lasted long enough.
    private func settle(_ issues: Set<QualityIssue>, at time: TimeInterval) -> Set<QualityIssue> {
        let changed = issues.symmetricDifference(reported)
        changes = changes.filter { changed.contains($0.key) }
        for issue in changed where changes[issue] == nil {
            changes[issue] = time
        }
        let lasting = changes.filter { time - $0.value >= Self.settlingTime }.keys
        changes = changes.filter { !lasting.contains($0.key) }
        return reported.symmetricDifference(lasting)
    }
}
