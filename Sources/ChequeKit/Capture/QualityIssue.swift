/// A reason the camera's view of a cheque is not good enough yet, to tell the user what to change.
///
/// An issue holds the scan back until it is gone, so that the image it returns is worth keeping. Only ``moving`` does not
/// while the front is scanned.
@_spi(Experimental) public enum QualityIssue: Hashable, Sendable, CaseIterable {
    /// No cheque is in view, or it is turned or tilted too far to be told apart as one.
    case chequeNotFound
    /// The cheque runs over the edge of the frame, or nearly: the camera should move away or be centred on it.
    case cutOff
    /// The cheque fills too little of the frame: the camera should come closer.
    case tooFar
    /// The cheque is too dark.
    case tooDark
    /// The cheque is so bright that its paper is losing its detail.
    case tooBright
    /// The cheque is blurred, mostly because the camera is too close to focus. A back with nothing printed or written on
    /// it counts as blurred too, as the two look the same.
    case blurred
    /// The cheque or the camera is moving, which can smear the image. A front that can be read is accepted all the same.
    case moving
    /// The cheque still shows its front, while its back is scanned.
    case notTurnedOver
}
