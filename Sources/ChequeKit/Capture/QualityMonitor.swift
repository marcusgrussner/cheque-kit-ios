/// Reports the quality issues of the frames a scan reads, each time they change.
///
/// A single frame can miss a cheque that the frames around it show, so an issue starts once two frames in a row have it,
/// and ends once two in a row do not. Otherwise the guidance the user sees would flicker.
actor QualityMonitor {
    /// Finds the cheque in a frame, if there is one.
    private let view: @Sendable (SourceFrame) throws -> ChequeView?
    private let report: @Sendable (Set<QualityIssue>) async -> Void

    private var previous: (view: ChequeView?, issues: Set<QualityIssue>, interruptions: Int)?
    private var reported: Set<QualityIssue> = []

    /// Creates a monitor.
    ///
    /// - Parameters:
    ///   - view: Finds the cheque in a frame.
    ///   - report: Receives the issues each time they change, starting from none. The next frame waits for it.
    init(
        view: @escaping @Sendable (SourceFrame) throws -> ChequeView?,
        report: @escaping @Sendable (Set<QualityIssue>) async -> Void
    ) {
        self.view = view
        self.report = report
    }

    /// Checks the next frame, and reports its issues if they changed. A frame that cannot be processed is skipped.
    func check(_ frame: SourceFrame) async {
        let found: ChequeView?
        do {
            found = try view(frame)
        } catch {
            return
        }
        // Across an interruption, two frames were not taken in a row.
        let last = previous?.interruptions == frame.interruptions ? previous : nil
        let issues = ChequeView.issues(of: found, after: last?.view)
        previous = (found, issues, frame.interruptions)
        guard let last else { return }
        let settled = issues.intersection(last.issues).union(reported.intersection(issues.union(last.issues)))
        guard settled != reported else { return }
        reported = settled
        await report(settled)
    }
}
