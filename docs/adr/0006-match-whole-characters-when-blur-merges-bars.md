# Match whole characters when blur merges the bars of the CMC-7 line

When the bar decoder of ADR-0004 gives no verified reading, ChequeKit matches the line character by character against the shapes of the CMC-7 font. ADR-0004 asked to be reopened by the first real photo whose line fails to read, and the first 4K frames from a hand-held phone all did: the camera focuses barely as close as a cheque must be held to fill the frame, so the frames are blurred, and not evenly along the line. The bars merge, and no ink threshold brings them back; ten were tried on those frames and none read one. The matcher needs no threshold. It compares the darkness along five horizontal slices of the line with each of the 13 characters drawn at six amounts of blur, and finds the 34 characters that together match best in the fixed layout of a line. The slices matter: the bars of the font are broken so that people can read the characters too, and those breaks tell apart characters whose intervals blur has merged. The shapes and the spacing were measured on real cheques.

The layout makes the matcher give 30 digits even where there is no line, so a match alone proves little: one wrong line in a thousand passes the three check digits. A line is accepted only when it is the best match at any scale tried, passes its check digits, repeats at three neighbouring scales and has no digit that is nearly a tie. The line's placement competes too: placed slightly off or at a slant, the matcher read the same wrong line at every scale, so it moves to wherever the line matches better and accepts nothing until no placement beside it does. The matcher never returns an unverified reading and never changes a digit to make the check digits pass.

The matcher reads the three photos and eight of the nine frames we have; no cheque is found in the ninth. Over the evaluation's 12 variants of each, correct readings went from 14 to 127 of 144, with no false accept. Starting it from about 3,000 wrong placements on those images gave no false accept either, where 16 of 6,200 passed before placements competed.

ADR-0004 still holds for sharp photos. Replacing the bar decoder was rejected for now: it already reads them, in a quarter of the time a failed search takes, and its unverified readings are the ones host apps get.

## Consequences

- A frame that the bar decoder cannot read costs its whole search over rotations before the matcher runs. Running the matcher first would read frames faster, and is worth measuring once a scan works on a device.
- The matcher needs the cheque found and straightened: it allows a size error of 6% below to 10% above, and a slight skew.
- The evidence comes from three cheques of one bank, and the shapes, the spacing and the limits were set on those same cheques, so these numbers do not show how the matcher does on a new one. A cheque from another bank whose line sits or is spaced differently may need other limits.
- Every new sample, above all from another bank, should go through the evaluation before a release relies on this.
- Motion blur and focus are still worth improving at the camera: the final photo of ADR-0005 depends on them.
