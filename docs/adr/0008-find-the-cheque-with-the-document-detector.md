# Find the cheque with Vision's document detector

The cheque is found with `VNDetectDocumentSegmentationRequest`, which looks for a sheet of paper, instead of `VNDetectRectanglesRequest`, which looks for four straight edges. On a light table, or with the shadow of the hand or the phone across it, a cheque barely shows its edges. In 100 frames and photos of three cheques taken with an iPhone 13 Pro on a white table, sharp and out of focus, the rectangle detector found a cheque of a plausible size and shape in 21 and the document detector in 98. Live on that iPhone, on a white table, the figures were 16 of 127 frames and 127 of 127; on a dark surface both found it in every frame. It is no slower: 27 ms a frame against 32. On the evaluation's samples, 131 of 144 reads were correct instead of 127, with no false accept in either.

The document detector always names a place, even when it sees no document, so a place counts only when Vision is at least 0.5 sure of it and it has the shape of a cheque.

Trying one detector and then the other was rejected: every frame without a cheque would cost both, and the rectangle detector also finds rectangles that are no cheque.

## Consequences

- The corners are less exact: up to 20 pixels off on a synthetic cheque 1,400 pixels wide, against 5. The reader tolerates it.
- Under a shadow, a corner can land well inside the cheque: in 17 of the 100 images, all of backs, the image cropped to the corners would have lost a part of the cheque. Two opposite sides were then 9 to 15 degrees from parallel, against 5 at most otherwise, so the scanner takes more than 7 degrees for no cheque and waits. A back in such light therefore scans only once the shadow moves or the table is darker. `ChequeReader` does not check this, as a photo may be taken at an angle.
- A corner a little inside the cheque, by about 2% of its width, still passes. Finding the edges again around the corners is the next step if that matters.
- The document detector does not work on the simulator, where it answers with places that have nothing to do with the photo. There the rectangle detector stays, so that a host app can still read photos on the simulator. Only tests that run on a Mac or a device cover the document detector.
- A sheet of paper of about a cheque's shape, such as an envelope, can pass for one in single frames: 3 of 138 on that iPhone. The front still needs its CMC-7 line, and the back half a second of good frames.
- Vision's confidence is not a measure of quality: it was 0 for the 2 images missed, although their corners were about right. None of the 261 live frames of a whole cheque was below 0.98.
- The first frame after the app starts takes about a second, while Vision loads its model.
- The evidence comes from one iPhone and the cheques of one bank.
