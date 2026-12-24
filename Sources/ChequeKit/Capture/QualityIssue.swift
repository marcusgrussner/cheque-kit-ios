/// A reason the camera's view of a cheque is not good enough yet, to tell the user what to change.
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
    /// The cheque or the camera is moving, which smears the image.
    case moving
}
