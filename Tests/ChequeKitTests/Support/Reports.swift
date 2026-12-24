@_spi(Experimental) @testable import ChequeKit

/// Keeps the quality issues a scan reports, in order.
actor Reports {
    private(set) var all: [Set<QualityIssue>] = []

    func add(_ issues: Set<QualityIssue>) {
        all.append(issues)
    }
}
