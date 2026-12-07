/// Accepts a reading once two consecutive read frames give the same verified reading, as ADR-0005 requires.
///
/// Each frame the reader reads is one more chance for a misread to pass the check digits, so a verified reading counts
/// only when the next read frame repeats it. Any read frame that does not, whether it shows no line, an unverified
/// reading or another line, starts the count over. Frames dropped while the reader was busy were never read and are
/// not recorded.
///
/// ```swift
/// var agreement = FrameAgreement()
/// agreement.record(reading)  // nil
/// agreement.record(reading)  // reading
/// ```
struct FrameAgreement: Sendable {
    private var candidate: CMC7Reading?

    /// Records the outcome of reading one frame.
    ///
    /// - Parameter reading: The frame's reading, or `nil` when no well-formed line could be read on it.
    /// - Returns: The reading, when it is verified and the previous read frame gave the same; otherwise `nil`. After
    ///   accepting a reading, the next one needs two new frames.
    mutating func record(_ reading: CMC7Reading?) -> CMC7Reading? {
        guard let reading, reading.isVerified else {
            candidate = nil
            return nil
        }
        if reading == candidate {
            candidate = nil
            return reading
        }
        candidate = reading
        return nil
    }
}
